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

## Bağımlılıklar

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
| `plan` | Sırayla çalıştırılacak komutlar veya DLL kaynağı ile prefix'e göre hedef yol |

Varsayılan seçim `--preset recommended` olur. Bunun yerine `--only` ile virgül veya boşlukla ayrılmış adlar seçilebilir. Başka bir renderer'ın DLL'leri kurulamaz.

### Yerel cache

Varsayılan dizin `~/Library/Application Support/WineLauncher/cache/deps` olur. `WINE_LAUNCHER_DEPS_CACHE` doluysa yalnızca o dizin kullanılır. `~` kullanıcının ev dizinine, göreli yollar komutun çalıştırıldığı dizine göre açılır. CLI cache dizinini oluşturmaz ve dosya indirmez. Eski `engine/deps/` dizini otomatik taranmaz.

```sh
export WINE_LAUNCHER_DEPS_CACHE="$HOME/Wine Cache"
./engine/runner deps-check "Oyun 1"
./engine/runner deps-install "Oyun 1" --only vcredist --dry-run
```

Güvendiğiniz kaynaklardan edindiğiniz dosyaları aşağıdaki alt dizinlere yerleştirin. `dotnet/` yalnızca `--only dotnet` seçildiğinde gerekir.

| Ad | `cache_dir` altındaki kaynak | Prefix'teki denetim |
| --- | --- | --- |
| `vcredist` | `vcredist/vc_redist.x64.exe` | `vcruntime140.dll`, `msvcp140.dll` |
| `dotnet` | `dotnet/ndp48-x86-x64-allos-enu.exe` | `Microsoft.NET/Framework64/v4.0.30319/clr.dll` |
| `d3dcompiler` | `d3dcompiler/d3dcompiler_47.dll` | `d3dcompiler_47.dll` |
| `d3dmetal` | `d3dmetal/` içindeki DLL'ler | `dxgi.dll`, `d3d11.dll`, `d3d12.dll`, `d3d12core.dll` |
| `dxmt` | `dxmt/` içindeki DLL'ler | `dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `winemetal.dll` |
| `dxvk` | `dxvk/` içindeki DLL'ler | `dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll` |

Denetim 64 bit Windows prefix'ini varsayar. `.NET` yolu `drive_c/windows/` altındadır. Diğer DLL'ler `drive_c/windows/system32/` içinde aranır. PE başlığı ve mimari kontrol edilir. Wine'ın yerleşik DLL'leri ve yer tutucuları native DLL sayılmaz. Bu denetim dosyanın üreticisini, imzasını, sürümünü veya aynı adlı DLL'nin hangi renderer'a ait olduğunu doğrulamaz. Renderer profilleri CLI'ın tüm DLL tercihlerini kapsar. Wine'a gömülü renderer'lar ve macOS tarafındaki Metal/Vulkan bileşenleri ayrıca yapılandırılmalıdır.

`deps-install` yalnızca prefix'te eksik olan bileşenler için kaynak arar. Bir kaynak eksik veya geçersizse hem gerçek kurulum hem de `--dry-run` Wine başlatılmadan çıkış kodu 1 ile durur. Örneğin yukarıdaki önizleme şu yanıtı verebilir.

```json
{"ok":false,"error":"missing_local_source","missing":["/Volumes/Data/Wine Cache/vcredist/vc_redist.x64.exe"]}
```

Kaynaklar hazırsa `--dry-run` Wine başlatmadan ve log dahil hiçbir dosya yazmadan planı döndürür. Gerçek kurulumda yeni prefix için önce `wineboot -i` çalışır. CLI yerel yükleyicileri seçili `WINEPREFIX` içinde çalıştırır, eksik native DLL'leri kopyalar ve sonucu tekrar denetler. Başarılı yanıtta `installed` o çağrıda kurulan adları verir. Zaten kuruluysa liste boş olur. İşlem adımları, yükleyici çıktısı ve hatalar `logs/<ad>.log` dosyasına eklenir. Çalışma sırasında oluşan hatalarda tamamlanmış adımlar geri alınmaz.

## Grafik ve eşzamanlama

`WINEPREFIX` seçilen bottle'a işaret eder. `--hud` ile `MTL_HUD_ENABLED=1`, aksi halde `0` olur. `WINEESYNC` varsayılan olarak `1` değerini alır. Kapatmak için çağıran ortamda `WINEESYNC=0` ayarlayın.

`d3dmetal`, [`dxmt`](https://github.com/3Shain/dxmt/wiki/DXMT-Installation-Guide-for-Geeks) ve [`dxvk`](https://github.com/doitsujin/dxvk#how-to-use) seçenekleri `WINEDLLOVERRIDES` üzerinden DLL yükleme sırasını belirler. İlgili renderer ve uyumlu Wine kurulumu ayrıca gerekir. CLI bileşen indirmez. Native DLL bulunamazsa Wine yerleşik bileşenlerine dönebilir.

## Testler

`python3 -m unittest discover -s engine/tests -v` komutu geçici dizinlerde sahte Wine ile çalışır.
