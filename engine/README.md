# Wine Launcher CLI

`runner` Python 3.8+ standart kitaplığını kullanır. Komutları proje kökünden çalıştırabilirsiniz.

```sh
./engine/runner create --name "Oyun 1" --renderer dxmt
./engine/runner list --json
./engine/runner run --bottle "Oyun 1" --exe "/Games/Oyun 1/game.exe" --hud --dry-run
./engine/runner run --bottle "Oyun 1" --exe "/Games/Oyun 1/game.exe" --hud
./engine/runner logs --bottle "Oyun 1"
```

Her çağrı stdout'a tek bir JSON nesnesi yazar. Başarıda `ok` değeri `true` ve çıkış kodu 0 olur. Hatalarda çıkış kodu 1 olur ve yanıt `{"ok":false,"error":"..."}` biçimindedir.

- `create`, `engine/bottles/<ad>/` dizinini ayırır. Wine bu prefix'i ilk gerçek çalıştırmada hazırlar. `create` ve `list --json` yanıtlarındaki `path` mutlak prefix yoludur.
- `run --dry-run`, argüman dizisini `command` ve yönetilen dört ortam değişkenini `env` alanında döndürür. Wine veya oyun kurulu olmadan da kullanılabilir. Wine bulunamazsa önizlemede komut adı `wine` olur.
- `run`, PATH üzerinde önce `wine`, ardından `wine64` arar. Programın dizininde çalışır ve işlem bitene kadar bekler. Başarıda `exit_code` ve mutlak `log` yolunu döndürür. GUI bu çağrıyı ana iş parçacığının dışında yapabilir.
- `logs`, `logs/<ad>.log` içindeki birleşik stdout ve stderr çıktısının son 64 KiB bölümünü `logs` alanında metin olarak verir. Henüz log yoksa bu alan boş metindir.

## Bağımlılıklar ve indirme

```sh
./engine/runner deps-recommend "Oyun 1" --game gtav
./engine/runner deps-check --bottle "Oyun 1" --game gtav
./engine/runner deps-install "Oyun 1" --game gtav --preset recommended --dry-run
./engine/runner deps-install "Oyun 1" --game gtav
./engine/runner deps-install "Oyun 1" --only vcredist,d3dcompiler
./engine/runner deps-install "Oyun 1" --only dotnet --dry-run
```

Üç komut da bottle adını ilk argüman olarak veya `--bottle` ile alır. `--game gtav` yalnızca o çağrıya uygulanır. `deps-recommend` yanıtındaki `profile` alanı donanım, oyun ve kayıtlı renderer seçimini, `recommended` ise bağımlılık adlarını verir. Profil her zaman `vcredist` ve seçili renderer'ı içerir. Apple Silicon üzerinde DXMT ve D3DMetal profillerine, ayrıca her platformda GTAV profiline `d3dcompiler` eklenir. Bunlar önerilerdir. `.NET` gereken oyunlar için `--only dotnet` kullanılabilir.

`deps-check` Wine başlatmadan ve dosya yazmadan kurulum planını döndürür. Yerel kaynaklar eksik olsa da denetim tamamlandığında `ok` değeri `true` olur. Kurulumun gerekip gerekmediğini aşağıdaki alanlardan kontrol edin.

| Alan | İçerik |
| --- | --- |
| `cache_dir` | Üç komutun kullandığı mutlak yerel kaynak dizini |
| `wine`, `missing_host` | Wine'ın mutlak yolu veya `null`, PATH üzerinde bulunmayan sistem bağımlılıkları |
| `selected`, `missing` | Kontrol edilen bağımlılıklar ve bunlardan eksik olanların adları |
| `missing_files` | Bağımlılık adına göre prefix içinde eksik veya uyumsuz DLL yolları |
| `missing_sources` | Kurulum için gerekli eksik veya geçersiz yerel dosyaların mutlak yolları |
| `host_dependencies` | Mac bileşenlerinin adı, kurulum durumu, gereklilik bilgisi ve eksikse yapılacak işlem |
| `downloads` | İndirilecek her paketin adı, HTTPS adresi ve beklenen SHA-256 değeri |
| `runtime` | Hazırlanacak Wine dağıtımı veya `null` |
| `plan` | Sırayla çalıştırılacak komutlar veya DLL kaynağı ile prefix'e göre hedef yol |

Varsayılan seçim `--preset recommended` olur. Bunun yerine `--only` ile virgül veya boşlukla ayrılmış adlar seçilebilir. Başka bir renderer'ın DLL'leri kurulamaz.

### Paket kaynakları ve Mac desteği

`deps-install` eksik dosyaları önce `~/Library/Application Support/WineLauncher/cache/deps` altında arar. Dolu bir `WINE_LAUNCHER_DEPS_CACHE` değişkeni bu kökü değiştirir. `~` ev dizinine göre, göreli yollar çalışma dizinine göre açılır.

```sh
./engine/runner deps-install "Oyun 1" --dry-run
./engine/runner deps-install "Oyun 1" --download-only
./engine/runner deps-install "Oyun 1" --offline
./engine/runner deps-install "Oyun 1" --only wine
```

- `--dry-run` indirmeleri, sistem gereksinimlerini ve kurulum planını dosya yazmadan döndürür.
- `--download-only` indirilen arşivleri doğrular ve kullanıcıya özel çalışma ortamlarını cache içinde hazırlar. Windows yükleyicilerini başlatmaz.
- `--offline` indirme yapmaz. Kaynak eksikse `missing_local_source` ve mutlak dosya yollarını içeren `missing` dizisini döndürür.
- Varsayılan işlem gerekli paketleri HTTPS üzerinden indirir. Geçici dosyaların SHA-256 değerlerini kontrol ederek doğrulanan kaynakları cache'e taşır. Ardından planı yeniden hesaplar, Wine ile kurulumu çalıştırır ve prefix'i doğrular. `downloaded` hazırlanan paketleri, `installed` prefix'e kurulan bileşenleri gösterir. Bir hata oluşursa tamamlanan adımlar geri alınmaz.

| Bileşen | Kaynak ve kapsam |
| --- | --- |
| vcredist | [Microsoft VC++ x64](https://aka.ms/vc14/vc_redist.x64.exe) yükleyicisinin sabitlenmiş sürümü |
| d3dcompiler | Microsoft Windows SDK CAB paketinden x64 `d3dcompiler_47.dll` |
| dotnet | İsteğe bağlı Microsoft .NET Framework 4.8 çevrimdışı yükleyicisi |
| d3dmetal | [Gcenx Game Porting Toolkit 3.0-3](https://github.com/Gcenx/game-porting-toolkit/releases/tag/Game-Porting-Toolkit-3.0-3) içindeki Wine, D3DMetal ve GStreamer |
| dxmt | [DXMT 0.81](https://github.com/3Shain/dxmt/releases/tag/v0.81) ve winemetal.so ile özel Wine Stable kopyası |
| dxvk | [DXVK 3.2.1](https://github.com/doitsujin/dxvk/releases/tag/v3.2.1) x64 DLL’leri ve MoltenVK desteği |
| wine | Gerektiğinde [Gcenx Wine Stable 11.0_1](https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.0_1) |
| rosetta | Apple Silicon üzerinde x86_64 Wine için gerekir. Eksikse Terminal’de `softwareupdate --install-rosetta` ile Apple'ın adımlarını izleyin. |
| gstreamer | Medya desteği için isteğe bağlı [macOS çalışma ortamı](https://gstreamer.freedesktop.org/download/) |

Yönetilen D3DMetal ve DXMT ortamları eşleşen Wine modüllerini kullanır. GPTK 3 için ayrı bir `d3d12core.dll` gerekmez. İndirilen bileşenlerin lisanslarını kaynak sayfalarından inceleyin. Paket adresleri ve SHA-256 değerleri `engine/runner` içindeki `PACKAGES` tablosundadır. Yeni bir sürüm farklı bir özetle gelirse indirme doğrulaması durur.

### Elle sağlanan kaynaklar

| Ad | `cache_dir` altındaki kaynak | Prefix'teki denetim |
| --- | --- | --- |
| `vcredist` | `vcredist/vc_redist.x64.exe` | `vcruntime140.dll`, `msvcp140.dll` |
| `dotnet` | `dotnet/ndp48-x86-x64-allos-enu.exe` | `Microsoft.NET/Framework64/v4.0.30319/clr.dll` |
| `d3dcompiler` | `d3dcompiler/d3dcompiler_47.dll` | `d3dcompiler_47.dll` |
| `d3dmetal` | `d3dmetal/` içindeki DLL'ler | `dxgi.dll`, `d3d11.dll`, `d3d12.dll`, `d3d12core.dll` |
| `dxmt` | `dxmt/` içindeki DLL'ler | `dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `winemetal.dll` |
| `dxvk` | `dxvk/` içindeki DLL'ler | `dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll` |

Denetim 64 bit Windows prefix'ini varsayar. `.NET` yolu `drive_c/windows/` altındadır. Diğer DLL'ler `drive_c/windows/system32/` içinde aranır. PE başlığı ve mimari kontrol edilir. Wine'ın yerleşik DLL'leri ve yer tutucuları native DLL sayılmaz. Bu denetim dosyanın üreticisini, imzasını, sürümünü veya aynı adlı DLL'nin hangi renderer'a ait olduğunu doğrulamaz. Renderer profilleri CLI'ın tüm DLL tercihlerini kapsar. Wine'a gömülü renderer'lar ve macOS tarafındaki Metal/Vulkan bileşenleri ayrıca yapılandırılmalıdır.

## Grafik ve eşzamanlama

`WINEPREFIX` seçilen bottle'a işaret eder. `--hud` ile `MTL_HUD_ENABLED=1`, aksi halde `0` olur. `WINEESYNC` varsayılan olarak `1` değerini alır. Kapatmak için çağıran ortamda `WINEESYNC=0` ayarlayın.

Yönetilen Wine yolu renderer'a göre seçilir. D3DMetal ve DXMT ortamlarında `WINEDLLOVERRIDES` yerleşik modülleri seçer. Elle kurulan native DLL’ler ve DXVK için native önceliği kullanılır. Wine ayarları ve DLL denetimi oyun uyumluluğunu garanti etmez.

## Testler

`python3 -m unittest discover -s engine/tests -v` komutu geçici dizinlerde sahte Wine ile çalışır.
