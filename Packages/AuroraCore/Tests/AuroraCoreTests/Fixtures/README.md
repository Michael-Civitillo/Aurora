# Test fixtures

Recorded responses that the parsing tests run against.

| File | Source |
|---|---|
| `themeparks_*.json` | Recorded from api.themeparks.wiki on 2026-11-26 and trimmed to a subset of entries. Entries are otherwise unmodified. |
| `openmeteo_places.json` | Recorded from geocoding-api.open-meteo.com on 2026-11-26, with the long `postcodes` lists removed. |
| `rainviewer_maps.json` | Recorded from api.rainviewer.com/public/weather-maps.json on 2026-11-27, unmodified. |
| `openmeteo_forecast_documented.json` | Hand-built from Open-Meteo's documented response format. It is not a recording: replace it with a real response when one is available. |
