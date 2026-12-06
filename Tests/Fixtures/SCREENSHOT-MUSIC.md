# Screenshot music fixtures

These audio files are injected into **DEBUG screenshot builds only** by
`scripts/generate-app-store-screenshots.sh`. They are not app-target resources
and are never part of a Release/App Store build.

## English

- `real-music-watch-fixture.m4a` — “St. Louis Blues”, Handy’s Memphis Blues
  Band (1922). Public domain. Used for the English Now Playing and watch
  captures.

## German

All four recordings are from the Library of Congress National Jukebox,
mirrored by the Internet Archive, and are public domain under the Music
Modernization Act (recordings first published before 1929). Each excerpt is
trimmed to 22 seconds with short fades; the full recordings remain at the
source links.

| Fixture | Recording | Performer | Year | Source |
| --- | --- | --- | --- | --- |
| `screenshot-music-de-allerseelen.m4a` | “Allerseelen” (Richard Strauss) | Rita Fornia, Victor Orchestra | 1912 | <https://archive.org/details/loc-jukebox-131879-allerseelen> |
| `screenshot-music-de-das-wandern.m4a` | “Das Wandern” (Franz Schubert) | Karl Jörn | 1915 | <https://archive.org/details/loc-jukebox-651304-das-wandern> |
| `screenshot-music-de-still-wie-die-nacht.m4a` | “Still wie die Nacht” (Carl Bohm) | Ernestine Schumann-Heink | 1921 | <https://archive.org/details/loc-jukebox-42231-still-wie-die-nacht> |
| `screenshot-music-de-treue-liebe.m4a` | “Treue Liebe” (Friedrich Wilhelm Kücken) | Alma Gluck | 1915 | <https://archive.org/details/loc-jukebox-13189-treue-liebe> |

The matching `screenshot-art-de-*.jpg` files are the 78 rpm label images from
the same items, resized to 800×800 for the screenshot library.
