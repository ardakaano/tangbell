<p align="center">
  <img src="Resources/mandalina-logo.png" width="120" alt="Mandalina Zili logosu">
</p>

<h1 align="center">Mandalina Zili</h1>

<p align="center">
  <a href="https://github.com/ardakaano/mandalina-zili/actions/workflows/build.yml"><img src="https://github.com/ardakaano/mandalina-zili/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-yellow.svg" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-5-orange" alt="Swift 5">
</p>

> **English:** Mandalina Zili is a native macOS menu bar companion for
> [OpenCode](https://opencode.ai) and Claude Code. It shows running, waiting,
> completed, and failed agent sessions, plays a small bell animation, sends local
> notifications, and takes you back to the terminal tab that owns a session.
> It is local-only: the bridge binds to `127.0.0.1` and never sends prompts or
> code anywhere.

Mandalina Zili, OpenCode ve Claude Code oturumlarını macOS menü çubuğundan izleyen
tamamen yerel bir yardımcı uygulamadır. Menüde oturum başlığı, proje ve durum
görünür; bildirimler oturum bittiğinde veya onay beklediğinde haber verir.

## Ne yapar?

- Menü çubuğunda zil simgesi ve aktif oturum sayısı.
- **Çalışıyor / Onay bekliyor / Yanıt hazır / Hata** durumları.
- Oturumun kendi başlığını (`session.title`) menüde ve bildirimlerde gösterir.
- Yanıt hazır olduğunda macOS bildirimi gönderir.
- Bildirime veya menü satırına tıklayınca oturumun çalıştığı terminale gider:
  Terminal.app ve iTerm2'de tam sekme, Toros/Ghostty gibi uygulamalarda pencere
  öne gelir.
- `⌥` basılı tıklama proje klasörünü Finder'da açar.
- Çalışırken yavaşça sallanan, onay beklerken daha belirgin çalan, iş bitince
  kısa bir kutlama yapan ve hatada titreyen zil animasyonu. Hareketi Azalt
  açıksa animasyon otomatik durur.
- SwiftUI ayarlar penceresi: bildirim sesi, animasyon, girişte başlatma,
  entegrasyon kurulumu ve test bildirimi.

> "Yanıt hazır" yalnızca ajanın o turu bitirdiğini söyler; testlerin geçtiği
> veya işin doğrulandığı anlamına gelmez.

## Kurulum

### Hazır uygulama

[Releases](https://github.com/ardakaano/mandalina-zili/releases) sayfasından
`.dmg` dosyasını indir, aç ve **Mandalina Zili.app**'i Applications klasörüne
sürükle.

Uygulama ad-hoc imzalıdır ve notarize edilmemiştir. macOS Gatekeeper ilk açılışta
uyarabilir:

- Finder'da uygulamaya sağ tıkla → **Aç**, veya
- Terminal'de: `xattr -dr com.apple.quarantine "/Applications/Mandalina Zili.app"`

Yalnızca kaynağını ve yayınlanan `SHA256SUMS` dosyasını doğruladığın bir sürümü
çalıştır.

### Kaynaktan

Gereksinimler: macOS 13+, Xcode veya Apple Command Line Tools. Python gerekmez.

```bash
git clone https://github.com/ardakaano/mandalina-zili.git
cd mandalina-zili
./scripts/install.sh
```

Yalnızca derlemek için:

```bash
./scripts/build.sh
# çıktı: build/Mandalina Zili.app
```

## Bildirim izni

İlk açılışta macOS bildirim izni ister. İzin reddedildiyse:

1. Menü çubuğundaki zile tıkla.
2. **Bildirim izni kapalı — Ayarları aç…** satırına tıkla.
3. Sistem Ayarları → Bildirimler → **Mandalina Zili** bölümünde bildirimlere ve
   sese izin ver.
4. Odak (Focus) modunu ve "Bildirimleri sustur" ayarını kontrol et.
5. Bildirime tıklayınca terminale gitmesi için macOS "Mandalina Zili, Terminal'i
   kontrol etmek istiyor" diye sorarsa izin ver. Bu izin yoksa uygulama yine de
   terminali öne getirir; Terminal.app'te tam sekmeyi seçemez.

Bildirim izni olmadan menü çubuğu durumu ve animasyon çalışmaya devam eder.

## Entegrasyonlar

### OpenCode V2

Yerel eklenti şu konuma kurulur:

```
~/.config/opencode/plugins/mandalina-zili/index.js
```

Eklenti yalnızca oturum durumunu `127.0.0.1:8779` adresine gönderir. Prompt veya
kod göndermez. Kurulumdan sonra OpenCode dosyayı otomatik yükler; görünmezse
OpenCode'u yeniden başlat.

### Claude Code

`~/.claude/settings.json` içine dört HTTP hook'u eklenir:
`UserPromptSubmit`, `PermissionRequest`, `Stop`, `StopFailure`. Dosya önce
otomatik yedeklenir (`settings.json.mandalina-*`), diğer ayarlar korunur.

İki entegrasyonu da **Ayarlar… → Entegrasyonlar** bölümünden kurabilir,
güncelleyebilir veya kaldırabilirsin. CLI ile:

```bash
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --install-opencode
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --install-claude
```

## Durumlar

| Durum | Anlamı |
|---|---|
| Çalışıyor | Ajan yanıt üretiyor veya araç çalıştırıyor. |
| Onay bekliyor | Bir izin isteği seni bekliyor. |
| Yanıt hazır | Tur bitti; yanıtı kontrol edebilirsin. |
| Hata | Oturum hata ile bitti. |

Bildirim başlığı **oturum başlığıdır**. Başlık boşsa proje klasörünün adı
kullanılır. Bildirim gövdesi proje klasörünü ve ajanı ayrıca gösterir; böylece
aynı anda birden fazla oturum çalışsa bile hangisinin bittiğini ayırt edebilirsin.

Biten kayıtlar 30 dakika, çalışan/onay bekleyen kayıtlar 4 saat sonra menüden
düşer. Menü en fazla 8 satır gösterir.

## Gizlilik ve güvenlik

- Köprü yalnızca `127.0.0.1:8779` üzerinde dinler; dış ağa açılmaz.
- `Host` doğrulanır, `Origin` taşıyan tarayıcı istekleri reddedilir.
- Gövde sınırı 512 KB, istek zaman aşımı 3 saniyedir.
- Prompt, kod, dosya içeriği veya API anahtarı gönderilmez. Yalnızca oturum
  kimliği, proje adı, oturum başlığı, ajan adı, durum ve proje yolu kullanılır.
- Veritabanı ve dış ağ çağrısı yoktur. Veri bu Mac'ten çıkmaz.

Ayrıntılar: [SECURITY.md](SECURITY.md).

## Ayarlar

Menü → **Ayarlar…**:

- Yerel köprü durumu ve yeniden başlatma
- Bildirim sesi
- Menü çubuğu animasyonu (Hareketi Azalt açıksa otomatik durur)
- Girişte otomatik başlat (`SMAppService`)
- OpenCode eklentisi kur / güncelle / kaldır
- Claude Code hook'ları kur / kaldır
- Test bildirimi

## Sorun giderme

**Menüde "Köprü kurulamadı: 8779 portu kullanımda" yazıyor.**

```bash
lsof -nP -iTCP:8779 -sTCP:LISTEN
```

Aynı portu kullanan eski bir örneği kapat veya menüden **Köprüyü yeniden
başlat** seç.

**OpenCode oturumu menüde görünmüyor.**

`opencode plugin list` çıktısında `mandalina-zili` görünmeli. Görünmüyorsa
eklentiyi Ayarlar'dan yeniden kur ve OpenCode'u yeniden başlat.

**Claude Code durumu gelmiyor.**

`~/.claude/settings.json` içinde dört hook'un da olduğundan emin ol; Claude
Code'u yeniden başlat. Kurulum yedeği aynı klasörde `settings.json.mandalina-*`
adıyla durur.

**Bildirim gelmiyor.**

Sistem Ayarları → Bildirimler → Mandalina Zili. Odak modunu kapat. Test
bildirimi gönder.

**Tıklayınca terminale gitmiyor.**

Uygulama oturumun çalıştığı terminal sürecini `ps`/`lsof` ile bulur. Oturum
başka bir kullanıcıda, SSH içinde veya terminal süreci kapandıysa bulamaz ve
klasörü gösterir. Terminal.app/iTerm2 için otomasyon izni gerekir: Sistem
Ayarları → Gizlilik ve Güvenlik → Otomasyon → Mandalina Zili → Terminal.
Toros/Ghostty gibi uygulamalarda yalnızca uygulama öne getirilir; sekme seçimi
terminalin kendi desteğine bağlıdır.

**Eski Python köprüsü.**

Bu sürüm Python kullanmaz. `original/` klasörü eski prototipin yerel kopyasıdır;
lisansı belirsiz olduğu için bu depoya dahil edilmez.

## Kaldırma

1. Menü → **Mandalina Zili'nden çık**.
2. `/Applications/Mandalina Zili.app` dosyasını sil.
3. İsteğe bağlı: `~/.config/opencode/plugins/mandalina-zili/` klasörünü sil.
4. Claude hook'larını Ayarlar'dan kaldır veya `~/.claude/settings.json` içinden
   `http://127.0.0.1:8779/status` satırlarını temizle.
5. Giriş öğesini kapattıysan Sistem Ayarları → Genel → Giriş Öğeleri
   bölümünden kaldır.

## Geliştirme

```
Sources/
  main.swift             Uygulama girişi ve CLI yardımcıları
  AppDelegate.swift      Menü, bildirimler, ayarlar, entegrasyonlar
  BridgeServer.swift     127.0.0.1:8779 üzerinde hafif HTTP sunucusu
  StatusStore.swift      Oturum durumları, sıralama, bildirim kuyruğu
  StatusAnimator.swift   Menü çubuğu zil animasyonu
  SettingsModel.swift    Tercihler ve giriş öğesi
  SettingsView.swift     SwiftUI ayarlar penceresi
  TerminalFocus.swift    Oturumun terminal sekmesini bulma ve öne getirme
  Integrations.swift     OpenCode eklentisi ve Claude hook kurulumu
Resources/
  Info.plist
  mandalina-logo.png     Mandalina marka logosu (uygulama ikonu)
  mandalina-plugin.js    OpenCode V2 eklentisi
scripts/
  build.sh               Derleme + ikon + imza
  install.sh             Derleme + /Applications'a kurulum
  MakeIcon.swift         .icns üretimi
```

Faydalı komutlar:

```bash
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --status
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --notification-status
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --install-opencode
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --install-claude
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --locate-test "/proje/yolu"
"/Applications/Mandalina Zili.app/Contents/MacOS/Mandalina" --focus-test "/proje/yolu"
curl -s -H "Host: 127.0.0.1:8779" http://127.0.0.1:8779/state
```

CI, her push ve pull request'te uygulamayı macOS üzerinde derler ve imzayı
doğrular. Ayrıntılar: [CONTRIBUTING.md](CONTRIBUTING.md).

## English

Mandalina Zili is a small, native, local-first macOS menu bar app for OpenCode
and Claude Code. It listens for local session events, shows the session title and
state in the menu bar, animates a tangerine bell, and sends macOS notifications
when an agent finishes, needs approval, or fails. Clicking a menu row or
notification focuses the terminal that owns the session; Option-click reveals
the project folder. The local bridge binds to `127.0.0.1:8779`, rejects browser
origins, and never sends prompts, source code, or credentials anywhere.

Requirements: macOS 13+, Xcode or Command Line Tools. Build with
`./scripts/build.sh` or install with `./scripts/install.sh`. The app is
ad-hoc signed and not notarized.

## Lisans

Kaynak kod [MIT](LICENSE) lisansı altındadır. © 2026 Arda Kaan Özcan.

Mandalina adı ve logosu marka varlıklarıdır; MIT lisansı ticari marka hakları
vermez. Ayrıntılar: [NOTICE](NOTICE).

Bu proje bağımsız bir topluluk aracıdır; OpenCode veya Anthropic ile resmi bir
bağlantısı yoktur.

Katkılar için [CONTRIBUTING.md](CONTRIBUTING.md), güvenlik bildirimleri için
[SECURITY.md](SECURITY.md).
