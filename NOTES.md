# BottleDock 0.2.0 doğrulaması

macOS üzerinde 23 Python testi ve 4 Swift testi çalıştırıldı. GUI testleri süreç sonlanmasını, iki çıktı kanalının birlikte okunmasını, bağımlılık önizlemesini ve gerçek runner ile JSON iletişimini kapsar.

Command Line Tools kullanırken Swift Testing framework'ü otomatik bulunamıyorsa proje kökünden şu komutu çalıştırın.

```sh
fw=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
WINE_LAUNCHER_ROOT="$PWD" swift test --package-path gui \
    --build-system native -Xswiftc -F -Xswiftc "$fw" \
    -Xlinker -rpath -Xlinker "$fw" --enable-swift-testing
```

## Paket

```sh
./packaging/repack.sh dist
app=dist/stage/BottleDock.app
plutil -lint "$app/Contents/Info.plist"
codesign --verify --deep --strict "$app"
hdiutil verify dist/BottleDock-0.2.0.dmg
python3 packaging/smoke.py "$app"
```

Paket testi geçici HOME içinde hem temiz kurulum hem de eski bir runner'ın 0600 izinlerinden 0700 izinlerine yükseltilmesini denetler. Aynı test salt okunur bağlanan DMG'deki uygulamada da geçti. Test, veri kökünü, varsayılan ve özel cache yollarını, eksik kaynak yanıtlarını, HUD önizlemesini ve sahte Wine ile günlük akışını kontrol eder.

Uygulama ve gömülü Python çalışma ortamı arm64 ve x86_64 içerir. Çalışma testleri Apple Silicon üzerinde yapıldı. Geçici bottle’larda gerçek Wine ile D3DMetal, DXMT ve DXVK profillerinin kurulumları doğrulandı. D3DMetal profilinde Microsoft VC++ yükleyicisi ve D3DCompiler da denendi. Intel donanımı ve oyun içi grafikler test edilmedi. İmza ad-hoc, Apple noter onayı yoktur.
