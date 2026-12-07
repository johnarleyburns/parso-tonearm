# Screenshot music fixtures

These audio files are injected into **DEBUG screenshot builds only** by
`scripts/generate-app-store-screenshots.sh`. They are not app-target resources
and are never part of a Release/App Store build.

## English

- `real-music-watch-fixture.m4a` — “St. Louis Blues”, Handy’s Memphis Blues
  Band (1922). Public domain. Used for the English Now Playing and watch
  captures.
- `screenshot-art-en-st-louis-blues.jpg` — the public-domain 1914 sheet-music
  cover for W. C. Handy’s “St. Louis Blues”, from Wikimedia Commons
  (<https://commons.wikimedia.org/wiki/File:St._Louis_Blues_cover_1914.jpg>).
  Padded to 800×800 for the screenshot library so the English Now Playing
  capture shows real artwork instead of a placeholder.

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
| `screenshot-music-de-des-maedchens-klage.m4a` | “Des Mädchens Klage” | Frida Bennèche | 1916 | <https://archive.org/details/loc-jukebox-19146-des-m-dchens-klage> |
| `screenshot-music-de-der-verliebte-seemann.m4a` | “Der verliebte Seemann” | Karl Koch | 1923 | <https://archive.org/details/loc-jukebox-65827-der-verliebte-seemann> |
| `screenshot-music-de-es-hat-nicht-sollen-sein.m4a` | “Es hat nicht sollen sein” (Victor Nessler) | Carl Bernhart | 1901 | <https://archive.org/details/loc-jukebox-714654-es-hat-nicht-sollen-sein> |
| `screenshot-music-de-freiheit-die-ich-meine.m4a` | “Freiheit die ich meine” (Emil Muench) | Karl Groos | 1908 | <https://archive.org/details/loc-jukebox-722591-freiheit-die-ich-meine> |
| `screenshot-music-de-geh-n-wir-mal-rueber-zum-schmitt.m4a` | “Geh’n wir mal Rueber zum Schmitt” | Paul Nelva | 1923 | <https://archive.org/details/loc-jukebox-66883-geh-n-wir-mal-rueber-zum-schmitt> |
| `screenshot-music-de-im-gruenen-steierland.m4a` | “Im grünen Steierland” | Josef Pircher | 1922 | <https://archive.org/details/loc-jukebox-44007-im-gr-nen-steierland> |
| `screenshot-music-de-in-meiner-heimat.m4a` | “In meiner Heimat” (Eugen Hildach) | Max Bloch | 1921 | <https://archive.org/details/loc-jukebox-42067-in-meiner-heimat> |
| `screenshot-music-de-mir-is-alles-eins.m4a` | “Mir is alles eins” | Karl Kreisel | 1922 | <https://archive.org/details/loc-jukebox-63145-mir-is-alles-eins> |

The matching `screenshot-art-de-*.jpg` files are the 78 rpm label images from
the same items, resized to 800×800 for the screenshot library.
