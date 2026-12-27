import SwiftUI

/// A filmstrip keeps the swipe deck stationary. No decision actions or network loads.
struct DayContextView: View {
    let anchor: PhotoItem
    let date: Date
    @Environment(AppStore.self) private var store
    @State private var selection: String?
    @State private var preview = AsyncDerivedState<Request, [PhotoItem]>()
    private struct Request: Equatable, Sendable {
        let revision: UInt64
        let session: UUID?
    }

    var body: some View {
        let request = Request(revision: store.scopeRevision, session: store.session?.id)
        Group {
            // Each place or content record a background read resolves moves the
            // revision. The strip stays on screen while the day is re-read, so
            // a photo the user is zooming into never collapses into a spinner.
            if let items = preview.output {
                if items.isEmpty {
                    ContentUnavailableView(L("照片当前无法访问"), systemImage: "photo.badge.exclamationmark")
                } else if items.count == 1 {
                    ContentUnavailableView(L("当天没有其他符合条件的照片"), systemImage: "calendar")
                } else {
                    viewer(items)
                }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KachaAmbientBackdrop())
        .navigationTitle(LDate(date)).navigationBarTitleDisplayMode(.inline)
        .task(id: request) {
            let catalog = store.catalog, session = store.session, current = anchor
            await preview.update(query: request) { catalog.dayContext(for: current, session: session) }
        }
    }

    private func viewer(_ items: [PhotoItem]) -> some View {
        let index = items.firstIndex { $0.id == (selection ?? anchor.id) }
            ?? items.firstIndex { $0.id == anchor.id } ?? 0
        let item = items[index]
        return VStack(spacing: 14) {
            ZoomablePhotoStage(aspect: item.printAspectRatio, showsZoomControl: true) {
                PhotoImage(photo: item, fit: true, printCorners: 18)
            }
            .id(item.id)
            .clipShape(.rect(cornerRadius: 20))
            .padding(.horizontal, 12)
            HStack {
                Text(item.createdAt ?? date, style: .time)
                Spacer()
                Text(L("第 %@ 张 / 共 %@ 张", String(index + 1), String(items.count)))
                    .accessibilityIdentifier("day.position")
            }
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .padding(.horizontal, 20)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(items) { photo in
                            Button {
                                selection = photo.id
                                proxy.scrollTo(photo.id, anchor: .center)
                            } label: {
                                PhotoImage(photo: photo, thumbnailSize: 220)
                                    .frame(width: 68, height: 76)
                                    .clipShape(.rect(cornerRadius: 10))
                                    .overlay(alignment: .bottomLeading) {
                                        if photo.id == anchor.id {
                                            PhotoCornerMark(symbol: "pin.fill")
                                        } else if photo.isFavorite {
                                            PhotoCornerMark(symbol: "heart.fill")
                                        }
                                    }
                                    .printSelection(photo.id == item.id, radius: 10)
                                    .padding(3)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel([photo.id == anchor.id ? L("当前照片") : nil,
                                                 LDate(photo.createdAt ?? date, time: true),
                                                 photo.isFavorite ? L("系统已收藏") : nil].compactMap { $0 }.joined(separator: ", "))
                            .accessibilityAddTraits(photo.id == item.id ? .isSelected : [])
                            .accessibilityIdentifier("day.photo.\(photo.id)")
                            .id(photo.id)
                        }
                    }.padding(.horizontal, 14)
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .frame(height: 88)
                .onAppear { proxy.scrollTo(item.id, anchor: .center) }
            }
            Text(L("仅供查看，不改变本轮进度。"))
                .font(.footnote).foregroundStyle(KachaPalette.secondary)
                .multilineTextAlignment(.center).padding(.horizontal)
        }
        .padding(.vertical, 12)
    }
}
