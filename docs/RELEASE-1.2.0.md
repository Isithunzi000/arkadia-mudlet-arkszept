# ArkSzept v1.2.0

> **Dokument historyczny.** Archiwalny opis wydania 1.2.0 z dawnego panelu Lua.
> Aktualne wydanie po przejściu na okno webview to 1.10.0 — patrz `docs/RELEASES.md`.

Wydanie F10 paczki ArkSzept dla Mudleta. Ground truth protokołu pozostaje
`arkadia-dargoth-arkszept` v4.0.15 @ `6050cd8a`.

## Najważniejsze zmiany

- Pełny VoS: mikrofon i plik, PTT/fokus, trim/cap, Codec2 i Opus-diet, obowiązkowy
  podgląd, odsłuch wariantu, multicast, cooldown, autoplay, mute, kolejka i replay.
- Pełny IoS: decode → re-encode → preview, AVIF/WebP, presety, gray, caption,
  TTL, miniatura, zoom oraz odbiór przez helper.
- Dynamiczne caps: `0x12` bez gotowego helpera i `0x37` dopiero po poprawnym probe;
  degradacja i recovery bez utraty kontaktu, sesji, historii ani ustawień.
- Natywne E2E dwóch instancji Mudleta 5.0.1: parowanie, ToS/IoS/VoS, reakcje,
  TTL 30 s, restart z odzyskaniem kontaktu/sesji/historii/ustawień, kolejka VoS,
  obustronne WIPE, fallback i recovery.
- Cztery artefakty helpera: Windows x86_64, Linux x86_64, macOS arm64 i macOS
  x86_64, wraz z bibliotekami, licencjami, źródłami i skryptem rebuild/relink.

## Assety

- `arkadia_mudlet_arkszept.mpackage` — instalacja przez Package Manager.
- `arkadia_mudlet_arkszept.xml` — natywna paczka XML.

Docelowy klient testów to Mudlet 5.0.1. Profil gry musi używać UTF-8.

## Weryfikacja i otwarty zakres

Dwa lokalne buildy `.mpackage` są bajtowo identyczne. SHA-256:
`a3bb2bf20ce1e5f8af3eba72c2df92faa55301bcdaf2fa42be2394d270d67baa`.
SHA-256 XML: `8911ec811d93b86c8d97a84e06ae5cd8dabe6bfd24452e8f71ce6b18a77c48a5`.
Inspekcja potwierdza 68 plików helpera, dokładne manifesty, rozmiary, sumy SHA-256,
bity wykonywalne, licencje i źródła.

**Fizyczne F9B pozostaje otwarte po tym wydaniu.** Release nie jest dowodem
rzeczywistego mikrofonu, fizycznego odsłuchu, PTT/fokusu ani żywej Arkadii z drugim
klientem. Te testy wykonuje właściciel według `docs/F9B-PROTOKOL.md`; ewentualne
błędy wymagają osobnej naprawy RED→GREEN.
