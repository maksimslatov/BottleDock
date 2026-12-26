# BottleDock

macOS 14 ve üzeri, Swift 6 ve çalıştırılabilir bir `engine/runner` gerekir.
Proje kökünden başlatın.

```sh
swift run --package-path gui WineLauncher
```

Engine ayrı bir Git çalışma dizinindeyse `WINE_LAUNCHER_ROOT` değerini
`engine/` klasörünü içeren proje köküne ayarlayın. Örneğin bu dizin
`../wine-engine` ise aşağıdaki komutları kullanın.

```sh
export WINE_LAUNCHER_ROOT="$(cd ../wine-engine && pwd)"
swift run --package-path gui WineLauncher
```

Bir bottle oluşturun veya listeden seçin. `.exe Seç` ile dosyayı seçip
`Oyunu Başlat` düğmesine basın. Dry Run açıkken panelde komut ve ortam
değişkenleri görünür. Günlüğe dönmek veya oyun açıkken son satırları
okumak için paneldeki yenile düğmesini kullanın.

## Bağımlılıklar

Bir bottle seçin. **Bağımlılıkları Denetle** ile önerilen profili, Mac bileşenlerini ve indirilecek paketleri görebilirsiniz. **Dry Run** açıkken **Planı Göster** ağ kullanmaz. Kapalıyken **Eksikleri İndir ve Yükle** eksikleri indirip doğrular, ardından kurulumu çalıştırır. Bu işlemler için oyun seçmek gerekmez.

**Mac desteği** menüsü Rosetta, GStreamer ve D3DMetal lisans bağlantılarını içerir. Kurulum işlemleri ve olası hatalar seçili bottle’ın günlüğünde görünür.

## Test

```sh
swift test --package-path gui
```

Entegrasyon testi erişilebilir bir runner varsa geçici bir kopyasını
`gui/.build/` altında çalıştırır. Wine veya kurulu oyun gerekmez.
