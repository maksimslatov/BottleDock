# WineLauncher doğrulaması · 27 Aralık 2026

## Bulgular ve düzeltmeler

- İlk pakette imza ve plist geçerliydi. GUI açıldı. Varsayılan
  `WINE_LAUNCHER_ROOT` paketteki `Contents/Resources/Launcher` diziniydi.
  Ara betik verileri kullanıcı dizinine yazsa da kök, DMG üzerinde salt okunurdu.
  Başlatıcı artık `~/Library/Application Support/WineLauncher` dizinini
  kullanıyor. Runner kodu değişmeden burada `engine/runner` olarak çalışıyor.
  Önceki sürümün 0600 izinli kopyası 0700 ile yenileniyor. Bottle'lar
  `engine/bottles/`, günlükler `logs/` altında kalıyor. Elle verilen
  `WINE_LAUNCHER_ROOT` korunuyor.
- 65 KB günlük okuyan GUI testi alt süreç sonlandıktan sonra
  `Process.waitUntilExit()` içinde takıldı. Süreç örneği beklemeyi
  `Runner.call` içinde gösterdi. GUI şimdi bitiş işleyicisini başlatmadan önce
  kuruyor ve iki kanalı eşzamanlı okuyor. Başlatma hatasında boruları kapatıyor.

## Sonuçlar

- macOS arm64 üzerinde 8 backend testi geçti. Üç GUI testi ilk çalıştırmada
  ve sonraki beş turda geçti. CLI testleri için engine çalışma ağacının
  geçici kopyası kullanıldı.
- `plutil -lint`, `codesign --verify --deep --strict` ve `hdiutil verify` geçti.
  Uygulama arm64 ve x86_64 içeriyor. İmza ad hoc. Intel üzerinde çalıştırılmadı.
- Salt okunur DMG ve /tmp kopyası temiz kurulumda ve eski runner izinleriyle
  beşer saniye açık kaldı. Test süreçlerini kendimiz sonlandırdık. stdout ve
  stderr boştu. Çökme, dyld, ENOENT ve JSON ayrıştırma hatası gözlenmedi.
- `list --json`, `create`, `run --dry-run --hud`, `logs` ve sahte Wine ile
  log yazma/okuma geçti. Başarıda tek JSON nesnesi, `ok: true` ve kod 0,
  olmayan bottle için `ok: false`, hata metni ve kod 1 doğrulandı.
  Gerçek oyun ve grafik sürücüsü denenmedi.

## Tekrar çalıştırma

Mevcut, imzalı WineLauncher paketindeki Python ve runner kullanılır.
İkinci argüman yeni bir çıktı dizini olmalıdır. Test geçici HOME kullanır.

```sh
work=$(mktemp -d)
./packaging/repack.sh /tmp/WineLauncher.app "$work/release"
python3 packaging/smoke.py "$work/release/stage/WineLauncher.app"
```

Bu makinede Swift Testing için Command Line Tools framework yolunu açıkça
vermek gerekti. Engine çalışma ağacı yalnızca runner kaynağıdır.

```sh
fw=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
WINE_LAUNCHER_ROOT="$HOME/wine-engine" swift test --package-path gui \
    --build-system native -Xswiftc -F -Xswiftc "$fw" \
    -Xlinker -rpath -Xlinker "$fw" --enable-swift-testing
```
