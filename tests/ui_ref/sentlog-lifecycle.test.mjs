// Fala 1.12.0.1: surowy dziennik wyslanych ramek — bufor RAM-only.
// Czysty modul: src/arkadia_arkszept/sentlog.js. Okablowanie: statyczne
// asercje na arkszept_logic.js i arkszept_panel.js. Parzystosc:
// (dargoth) tests/sentlog-lifecycle.test.mjs.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { SENTLOG_CAP_BYTES, SENTLOG_TYPE_LABELS, createSentLog } from "../src/arkadia_arkszept/sentlog.js";
import { makeOverlayPanel, $, click } from "./overlay_testkit.mjs";

const OPTS = { timeout: 20000 };

// ---------------------------------------------------------------------------
// Modul czysty: semantyka bufora
// ---------------------------------------------------------------------------

function entry(over = {}) {
    return {
        contact: "Andrzej",
        frameType: "msg",
        bearer: "szept",
        msgId: "ABC",
        lines: ["szepnij andrzejowi 123ABDABC0102TRESC"],
        partial: false,
        ...over,
    };
}

test("append zapisuje wpis z timestampem, kontaktem, typem i liniami drutu", OPTS, () => {
    let t = 1000;
    const log = createSentLog({ now: () => (t += 1000) });
    const e = log.append(entry());
    assert.equal(e.ts, 2000);
    assert.equal(e.contact, "Andrzej");
    assert.equal(e.frameType, "msg");
    assert.equal(e.lines.length, 1);
    assert.equal(log.count, 1);
    assert.equal(log.entries().length, 1);
    assert.equal(log.capBytes, SENTLOG_CAP_BYTES);
});

test("domyslny cap to 1 MB i podaje sie go z deps", OPTS, () => {
    const log = createSentLog();
    assert.equal(log.capBytes, 1024 * 1024);
    const small = createSentLog({ capBytes: 200 });
    assert.equal(small.capBytes, 200);
    const bad = createSentLog({ capBytes: -5 });
    assert.equal(bad.capBytes, SENTLOG_CAP_BYTES);
});

test("cap bajtowy wyrzuca najstarsze wpisy i pilnuje rozmiaru", OPTS, () => {
    const log = createSentLog({ capBytes: 220, now: () => 1 });
    const names = ["A", "B", "C", "D"];
    for (const n of names) {
        log.append(entry({ contact: n, lines: ["x".repeat(80)] }));
    }
    assert.ok(log.sizeBytes <= 220, "sizeBytes=" + log.sizeBytes);
    const rest = log.entries().map((e) => e.contact);
    assert.ok(!rest.includes("A"), "najstarszy wpis nie wyrzucony");
    assert.equal(rest[rest.length - 1], "D");
});

test("pojedynczy wpis wiekszy od cap zostaje jako jedyny", OPTS, () => {
    const log = createSentLog({ capBytes: 100, now: () => 1 });
    log.append(entry({ contact: "Stary", lines: ["y".repeat(50)] }));
    log.append(entry({ contact: "Wielki", lines: ["z".repeat(500)] }));
    const all = log.entries();
    assert.equal(all.length, 1);
    assert.equal(all[0].contact, "Wielki");
    assert.ok(log.sizeBytes > 100, "rozmiar moze chwilowo przekroczyc cap dla jednego wpisu");
});

test("clear usuwa wpisy i zeruje liczniki", OPTS, () => {
    const log = createSentLog({ now: () => 1 });
    log.append(entry());
    log.append(entry({ contact: "Bogdan" }));
    assert.equal(log.count, 2);
    log.clear();
    assert.equal(log.count, 0);
    assert.equal(log.sizeBytes, 0);
    assert.equal(log.entries().length, 0);
});

test("filtr kontaktu zwraca tylko wpisy danego kontaktu, bez filtra wszystko", OPTS, () => {
    const log = createSentLog({ now: () => 1 });
    log.append(entry({ contact: "Anna" }));
    log.append(entry({ contact: "Bogdan" }));
    log.append(entry({ contact: "Anna", msgId: "DEF" }));
    assert.equal(log.entries("Anna").length, 2);
    assert.equal(log.entries("Bogdan").length, 1);
    assert.equal(log.entries("Cyryl").length, 0);
    assert.equal(log.entries(null).length, 3);
    assert.equal(log.entries().length, 3);
});

test("wpis czesciowy zachowuje flag partial i tylko wyslane linie", OPTS, () => {
    const log = createSentLog({ now: () => 1 });
    const e = log.append(entry({
        lines: ["linia-1", "linia-2", "linia-3"],
        partial: true,
    }));
    assert.equal(e.partial, true);
    assert.equal(e.lines.length, 3);
});

test("append odrzuca rekordy niebedace obiektem", OPTS, () => {
    const log = createSentLog({ now: () => 1 });
    assert.equal(log.append(null), null);
    assert.equal(log.append("zart"), null);
    assert.equal(log.count, 0);
});

test("etykiety typow ramek pokrywaja wszystkie typy parseFrame2", OPTS, () => {
    for (const t of ["offer", "accept", "reject", "reset", "msg"]) {
        assert.ok(SENTLOG_TYPE_LABELS[t], "brak etykiety dla " + t);
    }
    assert.ok(SENTLOG_TYPE_LABELS.unknown, "brak etykiety fallback");
});

// ---------------------------------------------------------------------------
// Okablowanie www: statyczne asercje na logic i panel
// ---------------------------------------------------------------------------

const logicSource = readFileSync(new URL("../src/arkadia_arkszept/arkszept_logic.js", import.meta.url), "utf8");
const panelSource = readFileSync(new URL("../src/arkadia_arkszept/arkszept_panel.js", import.meta.url), "utf8");

function fnBody(source, name) {
    const m = new RegExp("(?:async )?function " + name + "\\(").exec(source);
    if (!m) return "";
    const open = source.indexOf("{\n", m.index);
    if (open < 0) return "";
    let depth = 0;
    for (let i = open; i < source.length; i += 1) {
        if (source[i] === "{") depth += 1;
        else if (source[i] === "}") {
            depth -= 1;
            if (depth === 0) return source.slice(m.index, i + 1);
        }
    }
    return "";
}

test("sendFrameLines rejestruje w dzienniku wylacznie fizycznie wyslane linie", OPTS, () => {
    const body = fnBody(logicSource, "sendFrameLines");
    assert.notEqual(body, "", "brak sendFrameLines");
    assert.ok(body.includes("recordSentFrame"), "sendFrameLines bez recordSentFrame");
    const guard = fnBody(logicSource, "recordSentFrame");
    assert.notEqual(guard, "", "brak recordSentFrame");
    assert.ok(guard.includes("sentLines <= 0"), "recordSentFrame bez guardu sentLines > 0");
    assert.ok(guard.includes("sentLog.append"), "recordSentFrame bez sentLog.append");
    assert.ok(guard.includes("partial"), "recordSentFrame bez flagi partial");
    assert.ok(guard.includes("parseFrame2"), "recordSentFrame bez typu ramki z parseFrame2");
    const appends = body.split("sentLog.append").length - 1;
    assert.equal(appends, 0, "append poza recordSentFrame — obejscie guardu");
});

test("naglowek rozmowy ma chip dziennika obok chippow nosnika/TTL", OPTS, () => {
    assert.ok(panelSource.includes("log-chip"), "brak klasy chipu dziennika");
    assert.ok(panelSource.includes("Surowy dziennik"), "brak tooltipu chipu dziennika");
    const i = panelSource.indexOf("const logChip");
    const near = panelSource.slice(i, i + 1200);
    assert.ok(near.includes("peer.appendChild(logChip)"), "logChip nie wpiety do naglowka");
});

test("chip chowany poza rozmowa jak chip nosnika", OPTS, () => {
    const body = fnBody(panelSource, "renderBearerChipFn");
    assert.ok(body.includes("logChip.style.display"), "renderBearerChipFn nie steruje widocznoscia logChip");
});

test("destroy czysci bufor dziennika po stronie logiki i zamyka widok po stronie panelu", OPTS, () => {
    const body = fnBody(logicSource, "destroy");
    assert.ok(body.includes("sentLog.clear()"), "logic.destroy bez sentLog.clear()");
    const panelDestroy = panelSource.slice(panelSource.indexOf("function destroy("));
    assert.ok(panelDestroy.includes("closeLogView()"), "panel.destroy bez closeLogView()");
});

test("Escape zamyka dziennik jako pierwsza warstwa, a bindy sa blokowane", OPTS, () => {
    const body = fnBody(panelSource, "onDocKeydown");
    assert.notEqual(body, "", "brak onDocKeydown");
    assert.ok(body.includes("closeLogView"), "Escape nie zamyka dziennika");
    const i = body.indexOf("closeLogView");
    const zoom = body.indexOf("closeZoom");
    assert.ok(i >= 0 && (zoom < 0 || zoom > i), "dziennik musi zamykać sie PRZED zoomem obrazu");
    assert.ok(body.includes("logOpen ||"), "bind nagrywania nie jest blokowany przy otwartym dzienniku");
    assert.ok(panelSource.includes("logOpen"), "stan widoku nie istnieje");
});

test("widok dziennika: tylko RAM, kopiowanie i czyszczenie bez wplywu na historie", OPTS, () => {
    assert.ok(panelSource.includes("log-overlay"), "brak overlayu dziennika");
    assert.ok(panelSource.includes("Kopiuj całość"), "brak kopiowania calego");
    assert.ok(panelSource.includes("Wyczyść dziennik"), "brak czyszczenia");
    const clearBtn = panelSource.indexOf("Wyczyść dziennik");
    const near = panelSource.slice(clearBtn, clearBtn + 500);
    assert.ok(near.includes("sentLogClear()"), "czyszczenie nie czysci bufora");
    const d = fnBody(panelSource, "renderLogView");
    assert.notEqual(d, "", "brak renderLogView");
    assert.ok(!d.includes("localStorage"), "dziennik nie moze zapisywac do localStorage (RAM-only)");
    // API logiki udostepnia wpisy i czyszczenie
    assert.ok(logicSource.includes("sentLogEntries:"), "logic nie udostepnia sentLogEntries");
    assert.ok(logicSource.includes("sentLogClear:"), "logic nie udostepnia sentLogClear");
});

test("renderLogView: overlay MUSI trafic do .wrap, nie do shadow roota", OPTS, () => {
    // REGRESJA (bug z testow recznych 1.12.0.1): zmienne --arkszept-* i
    // jasny kolor zyja wylacznie na .wrap; :host{all:initial} daje poza nim
    // czarny tekst na przezroczystym tle = niewidzialny panel na scrimie.
    const d = fnBody(panelSource, "renderLogView");
    assert.notEqual(d, "", "brak renderLogView");
    assert.ok(d.includes("wrap.appendChild(ov)"), "overlay nie dokladany do .wrap");
    assert.ok(!d.includes("root.appendChild(ov)"), "overlay dokladany do shadow roota — poza zasiegiem zmiennych");
});

test("dziennik otwarty: overlay w poddrzewie .wrap (jsdom, behawioralny)", OPTS, () => {
    const ui = makeOverlayPanel();
    click(ui.win, $(ui.root, ".log-chip"));
    const ov = $(ui.root, ".log-overlay");
    assert.ok(ov, "overlay dziennika nie otwarty po kliknieciu chipu");
    assert.ok(ov.parentElement && ov.parentElement.classList.contains("wrap"),
        "overlay poza .wrap — zmienne CSS i kolor niedostepne (panel niewidoczny)");
    assert.ok($(ui.root, ".log-panel"), "brak panelu w DOM");
    assert.ok($(ui.root, ".log-empty"), "brak stanu pustego dziennika");
    // klik w scrim (samo tlo) zamyka widok
    ov.dispatchEvent(new ui.win.MouseEvent("click", { bubbles: true, cancelable: true, composed: true }));
    assert.equal($(ui.root, ".log-overlay"), null, "klik w scrim nie zamknal dziennika");
});
