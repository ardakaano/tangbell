# README media

The README links three screenshots. They are captured on a Mac with the app
running, because they show real macOS chrome (menu bar, notification banner,
settings window) that cannot be rendered anywhere else.

Capture them into this folder with these exact names:

| File | What to capture |
| --- | --- |
| `menu.png` | The open menu bar dropdown with at least two sessions in different states, plus the status line at the top. |
| `settings.png` | The Settings window (`menu → Settings…`) showing bridge status and the integrations section. |
| `notification.png` | A delivered notification banner, ideally the "reply ready" one. |

Suggested capture flow:

```bash
open -a Tangbell
# send a test session so the menu has something to show
curl -s -H "Host: 127.0.0.1:8779" -H 'Content-Type: application/json' \
  -d '{"id":"shot-1","project":"tangbell","title":"Refactor the bridge","agent":"OpenCode","state":"done","path":"/tmp"}' \
  http://127.0.0.1:8779/status
```

1. Click the bell in the menu bar, then press `⌘⇧4` and drag over the dropdown.
   Save as `menu.png`.
2. Open `Settings…`, press `⌘⇧4`, press `Space`, and click the settings window.
   Save as `settings.png`.
3. Use "Send test notification" from the menu, then capture the banner with
   `⌘⇧4` before it disappears.
4. Drop the temporary session again with `{"id":"shot-1","state":"closed"}`.

Keep the images under ~300 KB each (PNG, strip the alpha channel if it is large)
and do not include private project names, paths, or tokens.

## Referencing them

Once the files exist, the README section looks like this:

```markdown
<p align="center">
  <img src="docs/media/menu.png" width="420" alt="Tangbell menu showing two sessions">
  <img src="docs/media/settings.png" width="420" alt="Tangbell settings window">
</p>
```
