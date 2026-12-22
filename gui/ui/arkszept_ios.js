// arkszept_ios.js — adapter produkcyjny IoS (ArkSzept v1 pkt. 15).
// Port 1:1 rp 4.0.2 createWebIosAdapter (index.ts:606-706): dekodowanie
// createImageBitmap + canvas 2d, downscale do maxDim, enkodowanie AVIF
// (ravif WASM z bundle'a base64 — speed 8, decyzja 24; 7K-B1: enkod w Web
// Workerze z Blob URL, plan B main-thread przy braku workera/bledzie;
// subsample 0 = gray / 1 = yuv420p) albo WebP przez canvas.toBlob (fallback
// luma Rec.601 przy braku ctx.filter). Re-encode normatywny usuwa
// EXIF/metadane (15.5 pkt 2).
// MAIN world: modul wstrzykiwany jako <script type=module> na stronie
// arkadia.rpg.pl — createImageBitmap/canvas/toBlob dostepne (ryzyko 9).
// Testy wstrzykuja fake przez globalThis.__arkszeptIosAdapter (twin rp).
import createAvifEnc from "./avif_enc.js";
import { AVIF_WASM_B64 } from "./avif_wasm.js";
import {
  IMAGE_FORMAT_AVIF,
  IMAGE_MAX_DIM,
  IOS_RUNG_TIMEOUT_MS,
  readImageMetadata,
  validateDecodedImage,
  validateImageDimensions,
  validateImageInputBytes,
  validateImageRungGeometry,
  withIosTimeout,
} from "./ios.js";

// binaria WASM z base64 bundle'a (strictny b64 — dane sa nasze);
// identyczna receptura jak w arkszept_audio.js
function wasmFromB64(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

// Jeden kontrakt dla Blob, WASM i transferu: bufor obejmuje dokladnie
// biezacy widok, bez bajtow spoza byteOffset/byteLength.
function exactArrayBuffer(bytes) {
  const copy = new Uint8Array(bytes.byteLength);
  copy.set(bytes);
  return copy.buffer;
}

// 7K-B1: ravif AVIF w Web Workerze — enkod (speed 8, WASM ~sekundy na
// duzych pikselach) zdejmuje obliczenia z watku glownego (UI nie zawisa,
// kluczowe na WebKitGTK). Worker = classic z Blob URL: glue avif_enc.js
// pobierany tekstowo przez fetch, transformowany ESM -> classic (strip
// default export, import.meta.url -> self.location.href) i doklejany
// dispatch. arkadia.rpg.pl bez CSP (curl 2026-10-03, docs/plan-e2e-www.md
// §7K) — Blob URL dopuszczalny. Plan B: brak Worker/fetch albo init/encode
// error -> dotychczasowy main-thread (ravif ten sam, bitstream identyczny).
const WORKER_DISPATCH = `
// arkszept avif worker dispatch (doklejone po transformowanym glue)
var __arkszeptEnc = null;
self.onmessage = function (ev) {
  var m = ev.data;
  if (m.type === "init") {
    Module({ wasmBinary: new Uint8Array(m.wasm), locateFile: function (p) { return p; } })
      .then(function (M) { __arkszeptEnc = M.encode; self.postMessage({ type: "ready" }); })
      .catch(function (e) {
        self.postMessage({ type: "error", id: "__init__", message: String((e && e.message) || e) });
      });
  } else if (m.type === "encode") {
    try {
      var out = __arkszeptEnc(new Uint8Array(m.rgba), m.w, m.h, m.opts);
      if (!out) throw new Error("AVIF encode zwrocil null");
      var buf = out.buffer.slice(out.byteOffset, out.byteOffset + out.byteLength);
      self.postMessage({ type: "encoded", id: m.id, buf: buf }, [buf]);
    } catch (e) {
      self.postMessage({ type: "error", id: m.id, message: String((e && e.message) || e) });
    }
  }
};
`;

export function createWebIosAdapter() {
  let avifMod = null;
  let avifWarm = null;
  async function avif() {
    if (!avifMod) {
      avifMod = await createAvifEnc({
        wasmBinary: wasmFromB64(AVIF_WASM_B64),
        locateFile: (p) => p,
      });
    }
    return avifMod;
  }
  // Worker ma wlasna generacje. Timeout, blad i close uniewazniaja cala
  // generacje, dzieki czemu pozne zdarzenia nie trafia do nowych zadan.
  let avifWorker = null;
  let avifWorkerBootP = null;
  let avifWorkerUrl = null;
  let avifWorkerGeneration = 0;
  let avifClosed = false;
  let avifWorkerSeq = 0;
  const avifWorkerPending = new Map();
  function avifClosedError() {
    return new Error("Adapter obrazów jest zamknięty");
  }
  function avifWorkerFailAll(err) {
    for (const p of avifWorkerPending.values()) p.reject(err);
    avifWorkerPending.clear();
  }
  function avifWorkerTeardown(err) {
    avifWorkerGeneration += 1;
    const worker = avifWorker;
    const url = avifWorkerUrl;
    avifWorker = null;
    avifWorkerUrl = null;
    avifWorkerBootP = null;
    if (worker) {
      worker.onmessage = null;
      worker.onerror = null;
      try { worker.terminate(); } catch { /* zasob i tak jest odlaczony */ }
    }
    if (url) {
      try { URL.revokeObjectURL(url); } catch { /* jsdom: brak revoke */ }
    }
    avifWorkerFailAll(err);
  }
  function avifWorkerBootCurrent(generation, boot) {
    return !avifClosed && avifWorkerGeneration === generation && avifWorkerBootP === boot;
  }
  function avifWorkerBoot() {
    if (avifClosed) return Promise.reject(avifClosedError());
    if (avifWorkerBootP) return avifWorkerBootP;
    if (avifWorker) return Promise.resolve(avifWorker);

    const generation = avifWorkerGeneration;
    const boot = new Promise((resolve, reject) => {
      // Rejestr przed fetch pozwala close() przerwac takze oczekiwanie
      // na samo pobranie glue, nie tylko na odpowiedz ready.
      avifWorkerPending.set("__init__", { resolve, reject });
    });
    avifWorkerBootP = boot;
    void (async () => {
      if (typeof Worker !== "function" || typeof fetch !== "function")
        throw new Error("worker/fetch niedostepne");
      const glueUrl = new URL("./avif_enc.js", import.meta.url);
      const glueTxt = await (await fetch(glueUrl)).text();
      if (!avifWorkerBootCurrent(generation, boot)) throw avifClosedError();
      // ESM -> classic worker: strip default export, import.meta zakazany.
      const src = glueTxt
        .split("export default Module;").join("")
        .split("import.meta.url").join("self.location.href")
        + "\n" + WORKER_DISPATCH;
      avifWorkerUrl = URL.createObjectURL(new Blob([src], { type: "text/javascript" }));
      const w = new Worker(avifWorkerUrl);
      avifWorker = w;
      w.onmessage = (ev) => {
        if (!avifWorkerBootCurrent(generation, boot) || avifWorker !== w) return;
        const m = ev.data;
        if (m.type === "ready") {
          const p = avifWorkerPending.get("__init__");
          if (p) { avifWorkerPending.delete("__init__"); p.resolve(w); }
          return;
        }
        if (typeof m.id !== "string") return;
        const p = avifWorkerPending.get(m.id);
        if (!p) return;
        if (m.type === "encoded") {
          avifWorkerPending.delete(m.id);
          p.resolve(new Uint8Array(m.buf));
          return;
        }
        if (m.type === "error") {
          avifWorkerTeardown(new Error(m.message || "worker error"));
        }
      };
      w.onerror = (e) => {
        if (!avifWorkerBootCurrent(generation, boot) || avifWorker !== w) return;
        avifWorkerTeardown(new Error("worker onerror: " + (e && e.message)));
      };
      const wasm = exactArrayBuffer(wasmFromB64(AVIF_WASM_B64));
      w.postMessage({ type: "init", wasm }, [wasm]);
    })().catch((err) => {
      if (avifWorkerBootCurrent(generation, boot)) {
        avifWorkerTeardown(err instanceof Error ? err : new Error(String(err)));
      }
    });
    return boot;
  }
  async function encodeAvif(pxU8, w, h, opts) {
    if (avifClosed) throw avifClosedError();
    try {
      const operation = (async () => {
        const worker = await avifWorkerBoot();
        if (avifClosed) throw avifClosedError();
        const id = String(++avifWorkerSeq);
        const buf = exactArrayBuffer(pxU8);
        return await new Promise((resolve, reject) => {
          avifWorkerPending.set(id, { resolve, reject });
          try {
            worker.postMessage({ type: "encode", id, rgba: buf, w, h, opts }, [buf]);
          } catch (err) {
            avifWorkerTeardown(err instanceof Error ? err : new Error(String(err)));
          }
        });
      })();
      // Jeden limit obejmuje boot i enkod. Kazde wywolanie ma wlasny
      // timeout, a jego zadanie rozstrzyga sie dokladnie raz.
      return await withIosTimeout(operation, IOS_RUNG_TIMEOUT_MS);
    } catch (err) {
      if (avifClosed) throw avifClosedError();
      if (err && err.code === "IOS_RUNG_TIMEOUT") {
        avifWorkerTeardown(err instanceof Error ? err : new Error(String(err)));
      }
      const M = await avif();
      if (avifClosed) throw avifClosedError();
      const out = M.encode(pxU8, w, h, opts);
      if (!out) throw new Error("AVIF encode zwrocil null");
      return out;
    }
  }
  return {
    // warmup (pin planu W6.0): pre-instantiation WASM przy starcie —
    // pierwszy encode nie placi za start modulu; bezpieczny fail-silent.
    // 7K-B1: grzany tez worker (best-effort — plan B zostaje rozgrzany).
    warmup() {
      if (avifClosed) return Promise.resolve(null);
      if (!avifWarm) avifWarm = avif().catch(() => null);
      avifWorkerBoot().catch(() => null);
      return avifWarm;
    },
    async decodeImage(bytes) {
      validateImageInputBytes(bytes.byteLength);
      const metadata = readImageMetadata(bytes);
      // Znane naglowki odrzucaja bombe wymiarow przed wywolaniem dekodera.
      if (metadata) validateImageDimensions(metadata.width, metadata.height);
      const blob = new Blob([exactArrayBuffer(bytes)]);
      const targetFor = (width, height) => {
        validateImageDimensions(width, height);
        const scale = Math.min(1, IMAGE_MAX_DIM / Math.max(width, height));
        return {
          width: Math.max(1, Math.round(width * scale)),
          height: Math.max(1, Math.round(height * scale)),
        };
      };
      const sourceTarget = metadata && metadata.allowResize
        ? targetFor(metadata.width, metadata.height)
        : null;
      const resize = sourceTarget !== null &&
        (sourceTarget.width !== metadata.width || sourceTarget.height !== metadata.height);
      let bmp;
      if (resize && sourceTarget) {
        try {
          bmp = await createImageBitmap(blob, {
            resizeWidth: sourceTarget.width,
            resizeHeight: sourceTarget.height,
            resizeQuality: "high",
          });
        } catch (err) {
          // TypeError oznacza brak obslugi opcji. Blad samego obrazu
          // nie uzasadnia ponownego, pelnego dekodowania.
          if (!(err instanceof TypeError)) throw err;
          bmp = await createImageBitmap(blob);
        }
      } else {
        bmp = await createImageBitmap(blob);
      }
      try {
        // close() zeruje wymiary ImageBitmap (HTML spec; Chromium) —
        // wymiary czytamy PRZED close, inaczej encode dostaje 0x0
        const bmpW = bmp.width;
        const bmpH = bmp.height;
        const target = targetFor(bmpW, bmpH);
        // Silnik moze zignorowac resize. Canvas ma wtedy od razu
        // docelowe wymiary; pelny bitmapowy dekod nie jest dodatkowo
        // kopiowany do canvas o rozmiarze zrodla.
        const canvas = document.createElement("canvas");
        canvas.width = target.width;
        canvas.height = target.height;
        const g = canvas.getContext("2d");
        if (!g) throw new Error("brak canvas 2d");
        if (target.width === bmpW && target.height === bmpH) {
          g.drawImage(bmp, 0, 0);
        } else {
          g.drawImage(bmp, 0, 0, target.width, target.height);
        }
        const data = g.getImageData(0, 0, target.width, target.height);
        const decoded = {
          rgba: new Uint8Array(data.data.buffer.slice(0)),
          width: target.width,
          height: target.height,
        };
        validateDecodedImage(decoded);
        return decoded;
      } finally {
        bmp.close();
      }
    },
    async encodeImage(d, maxDim, quality, format, gray) {
      // downscale do maxDim (dluzsza krawedz), potem re-encode
      const geometry = validateImageRungGeometry(d, maxDim);
      const scale = Math.min(1, maxDim / Math.max(d.width, d.height));
      const w = geometry.width;
      const h = geometry.height;
      const canvas = document.createElement("canvas");
      canvas.width = d.width;
      canvas.height = d.height;
      const g = canvas.getContext("2d");
      if (!g) throw new Error("brak canvas 2d");
      g.putImageData(
        new ImageData(new Uint8ClampedArray(d.rgba), d.width, d.height), 0, 0);
      let outW = d.width, outH = d.height, src = canvas;
      let scaled = canvas;
      if (scale < 1) {
        scaled = document.createElement("canvas");
        scaled.width = w;
        scaled.height = h;
        const g2 = scaled.getContext("2d");
        if (!g2) throw new Error("brak canvas 2d");
        g2.drawImage(src, 0, 0, w, h);
        outW = w;
        outH = h;
      }
      if (format === IMAGE_FORMAT_AVIF) {
        const g2 = scaled.getContext("2d");
        if (!g2) throw new Error("brak canvas 2d");
        const px = g2.getImageData(0, 0, outW, outH);
        // ravif subsample: 0 = GRAYSCALE (konwersja RGB -> luma
        // Rec.601 — celowo TYLKO dla trybu gray, nigdy dla koloru!),
        // 1 = yuv420p, 2 = yuv422p, 3 = yuv444p.
        // 7K-B1: enkod w Workerze (nie blokuje watku glownego), plan B
        // main-thread w encodeAvif przy braku workera/bledzie.
        return await encodeAvif(
          new Uint8Array(px.data.buffer, px.data.byteOffset, px.data.byteLength),
          outW, outH,
          {
            quality, qualityAlpha: quality, denoiseLevel: 0,
            tileRowsLog2: 0, tileColsLog2: 0, speed: 8,
            subsample: gray ? 0 : 1,
            chromaDeltaQ: false, sharpness: 0, enableSharpYUV: false,
            tune: 0, bitDepth: 8,
          });
      }
      if (gray) {
        // A3 (1a): WebP w skali szarosci — preferowany filtr CSS
        // (jeden pass GPU), fallback reczna luma Rec.601 (Safari
        // bez ctx.filter, stary Chromium)
        const g3 = scaled.getContext("2d");
        if (!g3) throw new Error("brak canvas 2d");
        if ("filter" in g3) {
          g3.filter = "grayscale(1)";
          g3.drawImage(src, 0, 0, outW, outH);
          g3.filter = "none";
        } else {
          const id = g3.getImageData(0, 0, outW, outH);
          const dd = id.data;
          for (let i = 0; i < dd.length; i += 4) {
            const l = (dd[i] * 299 + dd[i + 1] * 587 + dd[i + 2] * 114) / 1000;
            dd[i] = dd[i + 1] = dd[i + 2] = l;
          }
          g3.putImageData(id, 0, 0);
        }
      }
      const blob = await new Promise((r) =>
        scaled.toBlob(r, "image/webp", quality / 100));
      if (!blob) throw new Error("canvas.toBlob webp zwrocil null");
      return new Uint8Array(await blob.arrayBuffer());
    },
    createImageUrl(bytes, format) {
      const mime = format === IMAGE_FORMAT_AVIF ? "image/avif" : "image/webp";
      return URL.createObjectURL(new Blob([exactArrayBuffer(bytes)], { type: mime }));
    },
    close() {
      if (avifClosed) return;
      avifClosed = true;
      avifWorkerTeardown(avifClosedError());
    },
  };
}
