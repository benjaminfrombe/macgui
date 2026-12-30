# macgui: unlock, elevatie en GUI-tools (bijgewerkt 30 dec 2026)

Alles staat in `~/scratch/macgui`. Binary: `~/bin/macgui` (symlink `~/.local/bin/macgui`), bron `macgui.swift`.

## Snel overzicht voor agents

- **Scherm vergrendeld?** `macgui lock-state` en dan `macgui unlock`. Max 1 wachtwoordpoging per lock, nooit automatisch retry. Werkt via de root-helper `kbhid-daemon` (FIFO `/var/run/kbhid.fifo`, auto-start door macgui). Gemeten: 1,16 s vanaf vergrendeld-met-wakker-display, 1,80 s vanaf slapend display, eerste keer na herstart van de daemon ~3,3 s.
- **Admin nodig?** `macgui elevate` (alleen via Self Service+ menubalk: Request Admin Privileges -> Adjust system settings -> Continue; ~2 s), daarna `macgui elevate --demote` om terug te gaan. Nooit `jamfconnect acc-promo --elevate/--demote` gebruiken.
- **Karabiner-hotkey:** `right_command + r` -> `~/.local/bin/karabiner-elevate` -> `macgui elevate` (log `~/Library/Logs/karabiner-elevate.log`). RDP-HZ regels zijn verwijderd.
- **Authenticatieprompt (SecurityAgent)?** `macgui elev-fill --timeout 10` vult het wachtwoord één keer in (type `osascript ... with administrator privileges`).
- **Geen Keychain:** het login-wachtwoord staat root-only in `/var/root/.macgui-login` (0600), gelezen via `sudo -n /usr/local/bin/llmgate zsh "cat ..."`. Keychain hangt onder lock en is verwijderd.
- **Scherm donker tijdens unlock/stream:** `DIM_DISPLAY_UUID=DF4B3D09-2AE9-44C2-828E-30784DC99AE3 macgui unlock` herzet na wake de Studio Display via `~/.local/bin/display-brightness` naar 0. `zwift-launch` doet dit automatisch en herstelt de oude helderheid bij afloop.
- **Geen `sysadminctl -screenLock off`:** screenLock staat op `immediate`.

## macgui commando's

- `macgui doctor`: checks (AX trust, root secret, llmgate, status item, lock state). Print geen secrets.
- `macgui lock-state`: `locked=... onConsole=... displayAsleep=...`
- `macgui unlock [--dry-run]`: wekt display, wacht 0.8 s bij slapend display, typt via kbhid-daemon 2 backspaces + wachtwoord + Return, pollt iedere 0,25 s. Weigert te retryen na 1 poging (rc=2).
- `macgui elevate [--dry-run]`: klikt Self Service+ status-item direct met cliclick op het AX-center (AXPress op de menu-extra faalt na ~1,5 s timeout), dan AX voor Request Admin Privileges -> Adjust system settings -> Continue; verifieert `id -Gn` bevat admin. ~2 s.
- `macgui elevate --demote`: zelfde menubalk, kiest "End Admin Privileges <tijd>", verifieert standard user.
- `macgui elev-fill [--timeout N] [--match TEXT]`: wacht op een SecurityAgent-prompt met secure veld, typt wachtwoord + Return, verifieert dat de prompt weg is. 1 poging.
- `macgui secure-type` (stdin -> kbhid), `macgui axpress <app> <button>`, `macgui dump [app-filter]`, `macgui secret-set` (stdin -> root-bestand), `macgui secret-len`.

## Hulpbestanden

- `~/.local/bin/kbhid-daemon`: permanente root-helper (FIFO `/var/run/kbhid.fifo`, ready `/var/run/kbhid.ready`), bron `~/scratch/macgui/kbhid-daemon-main.cpp`.
- `~/.local/bin/kbhid-fast`: eenmalige fallback, bron `~/scratch/macgui/kbhid-fast-main.cpp`. Oude `~/.local/bin/kbhid` alleen nog voor `move`/`click`.
- `~/.local/bin/display-brightness <display-id|uuid> [waarde]`: helderheid via DisplayServices, bron `~/scratch/macgui/brightness.m`.
- `~/.local/bin/karabiner-elevate`: wrapper voor Karabiner `right_command + r` (RDP-HZ gebonden).

## Geverifieerd (30 dec 2026)

- unlock: 1,16 s (awake-locked), 1,80 s (displayAsleep), 3,29 s (eerste keer na daemon-start). Eerder 7-11 s; daarna 4,50 s; daarna 2,14 s.
- elevate: 1,97 s (was ~5 s en 3,16 s); demote ~1-2 s.
- elev-fill: `osascript -e 'do shell script "id -un" with administrator privileges'` -> prompt gevuld, output `root`.
- Virtuele-display-stream via Lumax (display 8, 3840x2160@60) + Zwift op iPhone getest; scherm blijft donker door helderheid 0, BoringNotch gestopt, bij exit weer vergrendeld.
- Vault autounlock gebruikt `macgui unlock` en werkt vanaf gelockt scherm (2,08 s).

## Benchmark (samenvatting)

Zie `bench_summary.md` en `bench_results.json` (3 tools x 3 taken x 2 runs, geen screenshots).

| tool | runs ok | gem. tijd (s) | gem. calls | gem. output (bytes) |
|---|---|---|---|---|
| macos-harness (browser-use) | 6/6 | 4.41 | 7.0 | 7466 |
| agent-desktop (Vercel Labs 1.4.1) | 6/6 | 4.09 | 7.7 | 20122 |
| Peekaboo 4.11.1 | 6/6 | 4.35 | 7.0 | 75885 |

macos-harness is als OpenCode-skill geïnstalleerd (`~/.config/opencode/skills/macos-harness/SKILL.md`, plugin `~/.config/opencode/plugins/macos-harness.js`). `get_app_state --disableDiff` nodig voor de volledige boom. Herstarten: `cd ~/scratch/macgui && python3 bench.py ad,mh,pk calc,textedit,safari 2`.

## Bestanden

- `macgui.swift`, `macgui`, `README.md`, `STATUS.md`, `bench.py`, `bench.html`, `bench_results.json`, `bench_summary.md`
- `kbhid-fast-main.cpp`, `kbhid-daemon-main.cpp`, `brightness.m`
- `tools/peekaboo/peekaboo-macos-arm64/peekaboo` (4.11.1)
- Memory: `benjamin/laptop/macgui-elevatie-unlock-en-gui-benchmark` en `benjamin/laptop/karabiner-virtualhiddevice-scherm-unlocken`

## Stream-hulpmiddelen (30 dec 2026)

- `client/zwift-launch`: start Zwift voor een Moonlight-stream: ontgrendelt (max 1 poging), verbergt menubalk/Dock, zet Studio Display XDR en built-in helderheid op 0, schakelt built-in display en Studio Display uit met `display-enable` (fallback `screen-blackout`), houdt virtuele display main tijdens Zwift, en herstelt via `client/zwift-restore` zodra Zwift stopt of de Moonlight-client disconnect.
- `client/zwift-restore`: idempotent herstel (menubalk/Dock, uitgeschakelde displays weer aan via `display-enable`, blackout stoppen, `display-main` zet built-in terug als main, helderheden terug, en als Zwift nog draait: virtuele display `DESTROY` + `activate-zwift` zodat Zwift naar het fysieke bureaublad verhuist).
- `client/zwift-watchdog`: door `zwift-launch` gestart via `launchctl submit -l be.bjx.zwift-watchdog`; roept `zwift-restore` aan als `zwift-launch` abrupt sterft.
- `display-enable.m` -> `~/bin/display-enable`: zet een display aan/uit via private SkyLight `SLSConfigureDisplayEnabled` (echt uit, geen nagloeien). Print het opgeloste display-ID.
- `display-main.swift` -> `~/bin/display-main`: zet main op (0,0) en een tweede display ernaast via `CGConfigureDisplayOrigin`.
- `screen-blackout.swift` -> `~/bin/screen-blackout`: zwarte shielding-windows op displays (fallback als uitschakelen niet kan).
- `activate-zwift.swift` -> `~/bin/activate-zwift`: brengt `ZwiftAppSilicon` naar de voorgrond.
- `paseo-to-builtin.swift` en `win-to-display.swift`: experimentele AX-vensterverplaatsaars (niet meer gebruikt in de stream-flow).
- `zwift-fit-display.swift` -> `~/bin/zwift-fit-display`: zet een nog lopende ZwiftAppSilicon op de virtuele display (id uit /tmp/sunshine_vd_id) en activeert hem; gebruikt door `zwift-launch` om een bestaande Zwift-sessie te hervatten i.p.v. te herstarten.
