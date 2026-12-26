# Wine Launcher — Ortak Teknik Sözleşme (SPEC)

## Klasör Sahipliği
- `engine/` -> Backend / Wine Engine agent'ı (`feat/engine`)
- `gui/` -> GUI agent'ı (`feat/gui`)
- `logs/` -> Runtime logları (tüm agent'lar okuyabilir, engine yazar)
- `NOTES.md` -> Debug/Review agent'ı (`feat/debug`) bulgularını buraya yazar

## CLI Arayüzü (`./engine/runner`)
1. `runner create --name <ad> --renderer <d3dmetal|dxmt|dxvk>`
   - Yeni izole Wine prefix (bottle) oluşturur.
   - Çıktı (stdout JSON): `{"ok": true, "bottle": {"name": "...", "renderer": "...", "path": "..."}}`

2. `runner list --json`
   - Mevcut bottle'ları listeler.
   - Çıktı (stdout JSON): `{"ok": true, "bottles": [{"name": "...", "renderer": "...", "path": "..."}]}`

3. `runner run --bottle <ad> --exe <dosya_yolu> [--hud] [--dry-run]`
   - `--dry-run` varsa oyunu başlatmaz, çalışacak `WINEPREFIX` ve ortam değişkenlerini JSON olarak döner.
   - Normal modda oyunu başlatır ve logu `logs/<bottle>.log` dosyasına yazar.

4. `runner logs --bottle <ad>`
   - İlgili bottle'ın son log çıktısını döner.

## Hata Formatı
- Hata durumunda stderr yerine veya ek olarak JSON döner: `{"ok": false, "error": "kısa açıklama"}`
