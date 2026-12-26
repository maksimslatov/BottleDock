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

## Grafik ve eşzamanlama

`WINEPREFIX` seçilen bottle'a işaret eder. `--hud` ile `MTL_HUD_ENABLED=1`, aksi halde `0` olur. `WINEESYNC` varsayılan olarak `1` değerini alır. Kapatmak için çağıran ortamda `WINEESYNC=0` ayarlayın.

`d3dmetal`, [`dxmt`](https://github.com/3Shain/dxmt/wiki/DXMT-Installation-Guide-for-Geeks) ve [`dxvk`](https://github.com/doitsujin/dxvk#how-to-use) seçenekleri `WINEDLLOVERRIDES` üzerinden DLL yükleme sırasını belirler. İlgili renderer ve uyumlu Wine kurulumu ayrıca gerekir. CLI bileşen indirmez. Native DLL bulunamazsa Wine yerleşik bileşenlerine dönebilir.

## Testler

`python3 -m unittest discover -s engine/tests -v` komutu geçici dizinlerde sahte Wine ile çalışır.
