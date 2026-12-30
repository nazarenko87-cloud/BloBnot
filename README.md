# BloBnot 3

BloBnot на Rust: ядро в `crates/core`, программа для ПК в `app` (Tauri 2, экраны на TypeScript).

До конца третьего этапа программа работает только с копией базы. Копия и настройки лежат в `%USERPROFILE%\.bloknot3`, рядом с 2.x они не пересекаются. Другую папку для проб задаёт переменная `BLOBNOT_HOME`.

    cargo test                                  # ядро и связка с окном
    cd app && npm ci && npx tauri build --no-bundle   # target/release/blobnot3.exe

Проверки живого окна запускаются из пустой временной папки, данные в ней они создают сами:

    python <app>/tests/make_vault.py
    node <app>/tests/notes.mjs <blobnot3.exe>
    node <app>/tests/safety.mjs <blobnot3.exe>
    node <app>/tests/copy.mjs <blobnot3.exe>
