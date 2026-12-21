#!/usr/bin/env python3
"""Build static support/privacy drafts from the same text bundled in the app."""
from pathlib import Path
from html import escape
import plistlib

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / 'PhotoOrganize/Resources'
CONFIG = plistlib.loads((RESOURCES / 'ReleaseConfiguration.plist').read_bytes())
OUT = ROOT / 'release/site/dist'
OUT.mkdir(parents=True, exist_ok=True)

def page(lang, title, body):
    incomplete = not all(CONFIG.get(key) for key in ('operatorName', 'supportEmail', 'privacyEmail', 'supportURL', 'privacyPolicyURL'))
    banner = ('<aside>发布草稿 / Release draft — 运营者、联系方式与正式网址尚待补齐；不可直接用于提交。</aside>' if incomplete else '')
    for key in ("privacyEmail", "supportEmail"):
        email = escape(CONFIG.get(key, ""))
        if email:
            body = body.replace(email, f'<a href="mailto:{email}">{email}</a>')
    return f'''<!doctype html><html lang="{lang}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{escape(title)}</title><style>
:root{{color-scheme:light dark;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}}
*{{box-sizing:border-box}}body{{margin:0;background:#faf9f7;color:#252522;line-height:1.7}}
nav,main,footer{{max-width:780px;margin:auto;padding-left:28px;padding-right:28px}}
nav{{display:flex;gap:18px;flex-wrap:wrap;align-items:center;padding-top:28px;padding-bottom:28px;border-bottom:1px solid #e8e6e1;font-size:14px}}
a{{color:inherit;text-decoration-color:#b7b2a9;text-underline-offset:4px}}a:hover{{text-decoration-color:currentColor}}
main{{padding-top:56px;padding-bottom:72px}}h1{{font-size:clamp(34px,6vw,56px);line-height:1.15;letter-spacing:-.045em;margin:0 0 34px;font-weight:650}}
p{{font-size:16px;white-space:pre-wrap;margin:0 0 27px;color:#4d4c48}}
aside{{max-width:780px;margin:25px auto;padding:16px 28px;background:#fff4db}}
footer{{padding-top:28px;padding-bottom:48px;border-top:1px solid #e8e6e1;color:#77746e;font-size:13px}}
@media(prefers-color-scheme:dark){{body{{background:#191919;color:#f4f1e9}}p{{color:#cbc8c0}}nav,footer{{border-color:#383733}}footer{{color:#aaa59c}}a{{text-decoration-color:#68645c}}}}
</style>
<nav><a href="index.html">Pixort / 图甄</a> · <a href="privacy-zh-Hans.html">隐私政策</a> · <a href="privacy-en.html">Privacy</a> · <a href="support.html">支持 / Support</a> · <a href="https://beyondthisday.cc/pixort/support/">工作室 / Studio</a></nav>
{banner}<main><h1>{escape(title)}</h1>{body}</main><footer>© 2026 {escape(CONFIG.get('operatorName') or '运营者待确认 / Operator pending')}</footer></html>'''

for lang in ('en', 'zh-Hans'):
    text = (RESOURCES / f'{lang}.lproj/PrivacyPolicy.txt').read_text()
    contact = '\n\n' + ('运营者 / Operator: ' + (CONFIG.get('operatorName') or '待确认 / Pending'))
    contact += '\n隐私咨询 / Privacy: ' + (CONFIG.get('privacyEmail') or '待确认 / Pending')
    body = ''.join('<p>' + escape(part) + '</p>' for part in (text + contact).split('\n\n'))
    (OUT / f'privacy-{lang}.html').write_text(page(lang, '图甄隐私政策' if lang == 'zh-Hans' else 'Pixort Privacy Policy', body))

support = '''照片权限 / Photo access
在 iPhone 设置中更改图甄的照片权限，可选择部分照片或全部照片。
Change Pixort's photo access in iPhone Settings. You can allow selected photos or your entire library.

删除与恢复 / Deletion and recovery
最终删除需要确认。iCloud 照片删除可能同步到其他设备。恢复选项请查看系统照片 App 的“最近删除”。
Final deletion requires confirmation and may sync through iCloud Photos. Check Recently Deleted in Apple Photos for recovery options.

离线与待复核 / Offline and pending review
资源不可用时先保存选择，联网或资源可用后进入待复核并重新勾选，不会自动删除。
When a resource is unavailable, save your decision and review it later. Re-select pending items explicitly; the app never deletes automatically when connectivity returns.

受保护照片 / Protected photos
保护仅在图甄内排除清理，并非加密或系统级防删除。
Protection excludes photos from cleaning inside Pixort. It is not encryption or system-wide deletion protection.

问题反馈 / Contact
联系邮箱 / Support email: ''' + (CONFIG.get('supportEmail') or '待确认 / Pending') + '''
请说明 App 版本、iOS 版本及复现步骤，不必发送私密照片。
Include the app version, iOS version and steps to reproduce. Do not include private photos.'''
(OUT / 'support.html').write_text(page('zh-Hans', '帮助与支持 / Help & Support', ''.join('<p>'+escape(p)+'</p>' for p in support.split('\n\n'))))
(OUT / 'index.html').write_text(page('zh-Hans', '图甄，留下喜欢的。', '<p>Keep what you love.</p><p>用地点、设备、时间和照片内容选择整理范围。逐张右滑保留，左滑放入待删清单。删除前，你可以再次查看并确认。</p><p>Choose photos by place, camera, date and content. Swipe right to keep a photo or left to mark it for removal. Review your choices before confirming deletion.</p><p><a href="support.html">帮助与支持 / Help & Support</a></p>'))
print(OUT)
