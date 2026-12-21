import SwiftUI

struct PeopleFilterView: View {
    @Binding var selection: String?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var removal: String?
    @State private var confirm = false
    @State private var editing: PersonRename?

    var body: some View {
        let counts = store.origins.personCounts(in: store.source)
        let names = counts.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        NavigationStack {
            List {
                Section {
                    Button(L("不限")) { selection = nil; dismiss() }
                    ForEach(names, id: \.self) { name in
                        HStack {
                            Button {
                                selection = name
                                dismiss()
                            } label: {
                                HStack {
                                    Label(name, systemImage: "person.crop.circle")
                                    Spacer()
                                    if selection == name { Image(systemName: "checkmark") }
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }
                            Button {
                                editing = PersonRename(source: store.source, original: name, counts: counts)
                            } label: {
                                Image(systemName: "pencil").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(L("重命名「%@」", name))
                            .accessibilityIdentifier("people.rename")
                        }
                        .buttonStyle(.borderless)
                        .swipeActions {
                            Button(L("移除标记"), role: .destructive) { removal = name; confirm = true }
                        }
                    }
                } footer: {
                    Text(L("打开整理卡片的照片详情，点人物图标，为照片中的人命名。只显示你在图甄中确认的人物。"))
                }
                if !names.isEmpty {
                    Button(L("清除所有人物标记"), role: .destructive) { removal = nil; confirm = true }
                }
            }
            .confirmationDialog(L("移除人物标记？"), isPresented: $confirm, titleVisibility: .visible) {
                Button(removal.map { L("移除「%@」", $0) } ?? L("清除所有人物标记"), role: .destructive) {
                    if store.forgetPerson(removal), removal == nil || selection == removal { selection = nil }
                }
            } message: { Text(L("只清除本机图甄中的标记，不会删除照片。")) }
            .navigationTitle(L("已标记人物")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("完成")) { dismiss() } }
            .sheet(item: $editing) { edit in
                RenamePersonView(edit: edit, selection: $selection)
            }
        }
    }
}

private struct RenamePersonView: View {
    let edit: PersonRename
    @Binding var selection: String?
    @State private var draft: String
    @State private var failed = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    init(edit: PersonRename, selection: Binding<String?>) {
        self.edit = edit
        _selection = selection
        _draft = State(initialValue: edit.original)
    }

    var body: some View {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let conflict = edit.conflicts(with: name)
        NavigationStack {
            Form {
                Section {
                    TextField(L("名字或昵称"), text: $draft)
                        .autocorrectionDisabled().focused($focused).accessibilityIdentifier("people.newName")
                    if conflict {
                        Text(L("这个名字已有人使用，请换一个昵称。")).foregroundStyle(.red)
                            .accessibilityIdentifier("people.conflict")
                    } else if name.count > 50 {
                        Text(L("名字最多 50 个字符。")).foregroundStyle(.red)
                    } else if failed {
                        Text(L("改名未保存，请重新打开人物列表后再试。")).foregroundStyle(.red)
                    }
                } footer: {
                    Text(L("将更新「%@」的 %@ 处标记和相关筛选。不会修改系统相册。", edit.original, String(edit.counts[edit.original] ?? 0)))
                }
            }
            .navigationTitle(L("重命名人物")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("保存")) {
                        guard store.renamePerson(edit, to: name) else { failed = true; return }
                        if selection == edit.original { selection = name }
                        dismiss()
                    }
                    .disabled(conflict || name.isEmpty || name.count > 50 || name == edit.original)
                    .accessibilityIdentifier("people.renameSave")
                }
            }
            .onAppear { focused = true }
        }
    }
}

struct FaceLabelView: View {
    let photo: PhotoItem
    @Environment(AppStore.self) private var store
    @State private var faces: [FaceSample] = []
    @State private var loading = true
    @State private var selected: FaceSample?
    @State private var name = ""
    @State private var naming = false
    @State private var failed = false

    var body: some View {
        let marks = store.origins.marks(for: photo.id, source: store.source)
        List {
            if store.hasPhoto(photo.id), !store.isProtected(photo.id) {
                PhotoImage(photo: photo, fit: true, thumbnailSize: 760)
                    .frame(height: 210).listRowInsets(EdgeInsets())
                Section {
                    if loading { ProgressView() }
                    else if faces.isEmpty { Text(L("没有检测到清晰人脸，仍可为这张照片标记人物。")).foregroundStyle(.secondary) }
                    ForEach(faces) { face in
                        let label = marks.first { $0.modifiedAt == photo.modifiedAt && $0.matches(face.bounds) }?.name
                        HStack {
                            FaceIcon(face: face)
                            Button(label ?? L("添加名字")) { edit(face, label) }.buttonStyle(.borderless)
                            if let label {
                                NavigationLink { FaceSearchView(anchor: photo, face: face, name: label) } label: {
                                    Text(L("找相似人脸")).font(.subheadline)
                                }.fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Button { edit(nil, nil) } label: { Label(L("手动标记人物"), systemImage: "person.badge.plus") }
                        .accessibilityIdentifier("people.add")
                } footer: { Text(L("只在本机处理。保存名字和人脸位置，不保存人脸特征。")) }
                if !marks.isEmpty {
                    Section(L("已标记人物")) {
                        ForEach(marks) { mark in
                            HStack {
                                Text(mark.name)
                                Spacer()
                                Button(L("移除标记"), role: .destructive) {
                                    failed = !store.markPerson(nil, photo: photo, bounds: nil, replacing: mark.id)
                                }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
                if failed { Text(L("无法保存，请重新打开照片后再试。")).foregroundStyle(.secondary) }
            } else { Text(L("照片当前无法访问")) }
        }
        .navigationTitle(L("标记人物")).navigationBarTitleDisplayMode(.inline)
        .task(id: store.previewEpoch) {
            faces = []
            loading = true
            defer { loading = false }
            guard !store.isProtected(photo.id), photo.demoResource == nil,
                  let image = await store.preview(for: photo, size: CGSize(width: 768, height: 768), allowNetwork: false) else { return }
            let detected = await VisionSorting.shared.faces(in: image)
            if !Task.isCancelled { faces = detected }
        }
        .sheet(isPresented: $naming) {
            NavigationStack {
                Form {
                    if let selected { FaceIcon(face: selected) }
                    TextField(L("名字或昵称"), text: $name).accessibilityIdentifier("people.name")
                    ForEach(store.origins.people(in: store.source), id: \.self) { label in
                        Button(label) { name = label }
                    }
                }
                .navigationTitle(L("添加名字")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { naming = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("保存")) {
                            failed = !store.markPerson(name, photo: photo, bounds: selected?.bounds)
                            naming = false
                        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 50)
                        .accessibilityIdentifier("people.save")
                    }
                }
            }.presentationDetents([.medium, .large])
        }
    }

    private func edit(_ face: FaceSample?, _ label: String?) {
        selected = face; name = label ?? ""; naming = true
    }
}

private struct FaceIcon: View {
    let face: FaceSample
    var body: some View {
        Image(decorative: face.image, scale: 1).resizable().scaledToFill()
            .frame(width: 56, height: 56).clipShape(Circle())
    }
}

private struct FaceSearchView: View {
    let anchor: PhotoItem
    let face: FaceSample
    let name: String
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var cursor = 0
    @State private var searching = false
    @State private var finished = false
    @State private var paused = false
    @State private var results: [Match] = []
    @State private var queue: [String]?
    private struct Match: Identifiable {
        let photo: PhotoItem
        let face: FaceSample
        let distance: Float
        var id: String { photo.id }
    }
    var body: some View {
        List {
            Section {
                HStack { FaceIcon(face: face); Text(name).font(.headline) }
                Text(L("每次检查最多 30 张本机照片，跳过受保护项目。相似外观可能属于不同的人，请逐张确认。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if searching {
                    HStack {
                        ProgressView()
                        Text(L("已检查 %@ 张", String(cursor)))
                        Spacer()
                        Button(L("暂停")) { searching = false }
                    }
                } else if results.count >= 30 {
                    Text(L("请先确认或跳过候选照片。"))
                } else if !finished {
                    Button(cursor == 0 ? L("查找相似人脸") : L("继续查找")) { searching = true }
                } else { Text(L("已检查完可用照片")) }
                if paused { Text(L("低电量模式或设备较热，稍后可继续。")) }
                if cursor > 0 && !searching && results.isEmpty { Text(L("本批没有更多候选")) }
            }
            ForEach(results.filter { !store.isProtected($0.id) && store.hasPhoto($0.id) }) { match in
                VStack {
                    PhotoImage(photo: match.photo, fit: true, thumbnailSize: 640).frame(height: 180)
                    HStack {
                        FaceIcon(face: match.face)
                        Button(L("跳过")) { results.removeAll { $0.id == match.id } }
                        Spacer()
                        Button(L("确认是%@", name)) {
                            if store.markPerson(name, photo: match.photo, bounds: match.face.bounds) {
                                results.removeAll { $0.id == match.id }
                            }
                        }
                    }.buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle(L("找相似人脸")).navigationBarTitleDisplayMode(.inline)
        .task(id: searching, priority: .utility) { if searching { await search() } }
        .onChange(of: phase) { _, new in if new != .active { searching = false } }
        .onDisappear { searching = false }
        .onChange(of: store.energyLimited) { _, limited in
            if limited && searching { paused = true; searching = false }
        }
        .onChange(of: store.previewEpoch) { _, _ in
            searching = false; queue = nil; finished = false; cursor = 0; results = []
        }
    }

    private func search() async {
        paused = false
        defer { if !Task.isCancelled { searching = false } }
        if queue == nil {
            let catalog = store.catalog, excluded = store.session?.deletedIDs ?? []
            let worker = Task.detached(priority: .utility) {
                let hidden = catalog.protection.ids(for: catalog.source).union(excluded)
                var preferred: [String] = [], other: [String] = []
                for item in catalog.photos {
                    if Task.isCancelled { break }
                    guard !item.isVideo, !item.isScreenshot, !hidden.contains(item.id) else { continue }
                    let state = catalog.contentIndex.applying(to: item).contentClassification
                    if state?.hasPeople == true || catalog.origins.peopleMarks?[PhotoOriginIndex.key(item.id, source: catalog.source)] != nil { preferred.append(item.id) }
                    else if state == nil { other.append(item.id) }
                }
                return preferred + other
            }
            let ids = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            queue = ids
        }
        guard let queue, let reference = await VisionSorting.shared.reference(for: face) else { return }
        for id in queue.dropFirst(cursor).prefix(30) {
            guard !Task.isCancelled, phase == .active, !store.isProtected(anchor.id), store.hasPhoto(anchor.id) else { return }
            guard SortingEnergy.permitsAnalysis else { paused = true; return }
            guard results.count < 30 else { return }
            if id != anchor.id, let photo = store.photo(id), !store.isProtected(id),
               photo.personNames?.contains(name) != true,
               let image = await store.preview(for: photo, size: CGSize(width: 768, height: 768), allowNetwork: false),
               let (candidate, distance) = await VisionSorting.shared.closest(to: reference, in: image),
               !Task.isCancelled, !store.isProtected(id),
               !store.origins.marks(for: id, source: store.source).contains(where: { $0.matches(candidate.bounds) }) {
                results.append(Match(photo: photo, face: candidate, distance: distance))
                results.sort { $0.distance < $1.distance }
            }
            if Task.isCancelled { return }
            cursor += 1
        }
        finished = cursor >= queue.count
    }
}
