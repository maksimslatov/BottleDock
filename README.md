<p align="center"><img src="assets/BottleDock.png" alt="" width="112"></p>
<h1 align="center">BottleDock</h1>
<p align="center">macOS’ta Windows oyunları için ayrı Wine ortamları oluşturun, bağımlılıkları denetleyin ve çalıştırma komutunu önceden görün.</p>
<p align="center"><a href="https://github.com/maksimslatov/BottleDock/releases/latest">DMG’yi indir</a> · <a href="engine/README.md">CLI kılavuzu</a> · <a href="gui/README.md">Arayüz</a> · <a href="NOTES.md">Testler</a></p>

## İlk çalıştırma

1. macOS 14 veya daha yeni bir sürümde DMG’yi açın. **BottleDock.app** dosyasını Applications klasörüne sürükleyin.
2. Bottle için bir isim ve `d3dmetal`, `dxmt` veya `dxvk` seçin. Her bottle oyun dosyalarını, kayıt defterini ve ayarlarını ayrı bir Wine prefix’inde tutar.
3. **Bağımlılıkları Denetle** ile Wine, Rosetta, grafik ve medya desteğini inceleyin. **Dry Run** açıkken **Planı Göster** düğmesi indirme adreslerini ve komutları gösterir. Dry Run’ı kapatıp **Eksikleri İndir ve Yükle** ile kurulumu başlatın.
4. **.exe Seç** ile güvendiğiniz bir dosya seçin. **Oyunu Başlat** düğmesi Dry Run açıkken komutu gösterir. Gerçek kurulum veya çalıştırma için Dry Run’ı kapatın.

**Mac gereksinimleri.** Uygulama Apple Silicon ve Intel için derlenmiştir. Python pakete dahildir. D3DMetal için Apple Silicon gerekir. Apple Silicon üzerinde x86_64 Wine, [Rosetta](https://support.apple.com/102527) kullanır. Rosetta kurulumu kullanıcı onayı gerektirir. **Mac desteği** menüsünde Rosetta, isteğe bağlı GStreamer ve D3DMetal lisansı için bağlantılar bulunur.

**İmza.** Uygulamada ad-hoc imza kullanılır. Apple noter onayı ve Developer ID imzası yoktur. Gatekeeper açılışı engelleyebilir. Sürüm sayfasındaki SHA-256 değerini indirdiğiniz dosyayla karşılaştırın.

## Mimari

![SwiftUI arayüzünden JSON ile runner’a, yerel cache’e, Wine’a ve loglara uzanan veri akışı](assets/architecture.svg)

SwiftUI, Python CLI’ını ayrı bir süreçte çalıştırır. Her çağrı stdout’a tek bir JSON nesnesi yazar. Runner seçilen bottle’a ait `WINEPREFIX` ve DLL yükleme sırasını ayarlar. Oyun çıktısı ve kurulum günlükleri `logs/<bottle>.log` içinde tutulur. Bir bottle, güvenilmeyen programlara karşı güvenlik sınırı sağlamaz.

## Veri dizini ve bağımlılıklar

Önceki WineLauncher kurulumlarının verilerini kullanabilmek için dizin adı korunur. Uygulama ilk açılışta paket içindeki runner’ı kullanıcıya ait yazılabilir dizine kopyalar. Eski runner güncellenirken bottle’lar ve loglar yerinde kalır.

```text
~/Library/Application Support/WineLauncher/
├── engine/runner
├── engine/bottles/
├── logs/
└── cache/deps/
    ├── vcredist/vc_redist.x64.exe
    ├── d3dcompiler/d3dcompiler_47.dll
    ├── d3dmetal/3.0-3/         Game Porting Toolkit ve Wine
    ├── dxmt/0.81-wine11/       Wine ve DXMT
    ├── dxvk/                   x64 DLL’leri
    ├── wine/11.0_1/            Gerektiğinde Wine Stable ve MoltenVK
    └── dotnet/                 İsteğe bağlı .NET Framework 4.8
```

**İndirmeler.** BottleDock önce yerel kaynakları kullanır. Eksikler için Microsoft, [Gcenx](https://github.com/Gcenx/game-porting-toolkit/releases/tag/Game-Porting-Toolkit-3.0-3), [DXMT](https://github.com/3Shain/dxmt/releases/tag/v0.81) ve [DXVK](https://github.com/doitsujin/dxvk/releases/tag/v3.2.1) paketlerine HTTPS üzerinden erişir. Her indirme açılmadan önce sürümle sabitlenen SHA-256 değeriyle karşılaştırılır. Wine ve Windows bileşenleri DMG’ye dahil edilmez. Mac’teki mevcut Wine değiştirilmez. İndirdiğiniz bileşenlerin lisanslarını inceleyin.

`WINE_LAUNCHER_DEPS_CACHE` ile dizini değiştirebilirsiniz. `--download-only` cache'i hazırlar ve prefix'e yazmaz. `--offline` yalnızca yerel kaynakları kullanır. `--dry-run` ağ isteği yapmaz. Ayrıntılar için [CLI kılavuzuna](engine/README.md) bakın.

## Komut satırı

Aşağıdaki örnekleri kaynak deposunun kökünde çalıştırın. Bu kullanımda bottle’lar depo içindeki `engine/bottles/` altında tutulur. Arayüzün başka bir proje kökünü kullanması için `WINE_LAUNCHER_ROOT` ayarlanabilir.

```sh
./engine/runner create --name "Oyun 1" --renderer dxmt
./engine/runner list --json
./engine/runner deps-recommend "Oyun 1" --game gtav
./engine/runner deps-check "Oyun 1" --game gtav
./engine/runner deps-install "Oyun 1" --preset recommended --game gtav --dry-run
./engine/runner deps-install "Oyun 1" --download-only
./engine/runner deps-install "Oyun 1" --offline
./engine/runner deps-install "Oyun 1" --only wine --dry-run
./engine/runner run --bottle "Oyun 1" --exe "/Games/Oyun 1/game.exe" --hud --dry-run
./engine/runner logs --bottle "Oyun 1"
```

## Kaynaktan çalıştırma ve paketleme

Geliştirme için macOS 14+, Swift 6 ve Python 3.8+ gerekir. DMG üretimi ayrıca Python.org universal2 CPython 3.14 kurulumunu kullanır. Paketleme betiği CPython’ın lisansını ve yapılan değişikliklerin özetini uygulamanın `Contents/Resources` dizinine ekler.

```sh
python3 -B -m unittest discover -s engine/tests -v
swift test --package-path gui
swift run --package-path gui WineLauncher
# Çıktı için henüz var olmayan bir dizin seçin.
./packaging/repack.sh dist
python3 packaging/smoke.py dist/stage/BottleDock.app
```

Swift paketinin dahili hedef adı `WineLauncher` olarak kalır. [Test notlarında](NOTES.md) Command Line Tools ile Swift Testing ayarları ve doğrulama adımları bulunur.
