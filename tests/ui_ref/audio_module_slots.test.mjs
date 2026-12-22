import { after, test } from "node:test";
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { deferred } from "./audio_worklet_testkit.mjs";

const hooks = registerHooks({
  load(url, context, nextLoad) {
    if (url.endsWith("/arkszept_codec2.js")) {
      return {
        format: "module",
        source: "export default (options) => globalThis.__arkszeptTestCodec2Factory(options);",
        shortCircuit: true,
      };
    }
    if (url.endsWith("/arkszept_opus.js")) {
      return {
        format: "module",
        source: "export default (options) => globalThis.__arkszeptTestOpusFactory(options);",
        shortCircuit: true,
      };
    }
    return nextLoad(url, context);
  },
});
after(() => hooks.deregister());

const { createWebVosAdapter } = await import(
  "../src/arkadia_arkszept/arkszept_audio.js?audio-module-slots-test"
);

function codec2Module() {
  return {
    HEAPU8: new Uint8Array(16384),
    _c2_create: () => ({}),
    _c2_samples_per_frame: () => 320,
    _c2_bytes_per_frame: () => 8,
    _malloc: () => 4096,
    _c2_encode: () => undefined,
    _c2_decode: () => undefined,
    _c2_destroy: () => undefined,
    _free: () => undefined,
  };
}

function opusModule() {
  return {
    HEAPU8: new Uint8Array(16384),
    _vos_enc_create: () => ({}),
    _malloc: () => 4096,
    _vos_enc_encode: () => 0,
    _vos_enc_destroy: () => undefined,
    _free: () => undefined,
  };
}

function within(promise, ms = 100) {
  let timer;
  return Promise.race([
    promise,
    new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error("operacja nie rozstrzygnela sie natychmiast")), ms);
    }),
  ]).finally(() => clearTimeout(timer));
}

async function withFactories(codec2, opus, fn) {
  globalThis.__arkszeptTestCodec2Factory = codec2;
  globalThis.__arkszeptTestOpusFactory = opus;
  try {
    await fn();
  } finally {
    delete globalThis.__arkszeptTestCodec2Factory;
    delete globalThis.__arkszeptTestOpusFactory;
  }
}

const pcm = new Int16Array(320);
const bits = new Uint8Array(8);
const opusPcm = new Int16Array(960);

test("5.8: rownolegle Codec2 korzysta z jednej inicjalizacji", async () => {
  const gate = deferred();
  let calls = 0;
  await withFactories(() => {
    calls += 1;
    return gate.promise;
  }, () => Promise.resolve(opusModule()), async () => {
    const a = createWebVosAdapter();
    const encoding = a.encodeCodec2(pcm, 0);
    const decoding = a.decodeCodec2(bits, 0);
    try {
      // dynamiczny import modulu odklada wywolanie fabryki o co najmniej
      // jeden tick; czekamy na nie, zanim sprawdzimy wspoldzielenie slotu
      await within((async () => {
        while (calls === 0) await new Promise((r) => setImmediate(r));
      })());
      assert.equal(calls, 1);
    } finally {
      gate.resolve(codec2Module());
      await Promise.allSettled([encoding, decoding]);
      await a.close();
    }
  });
});

test("5.8: rownolegly Opus korzysta z jednej inicjalizacji", async () => {
  const gate = deferred();
  let calls = 0;
  await withFactories(() => Promise.resolve(codec2Module()), () => {
    calls += 1;
    return gate.promise;
  }, async () => {
    const a = createWebVosAdapter();
    const first = a.encodeOpusWebm(opusPcm, 48000);
    const second = a.encodeOpusWebm(opusPcm, 48000);
    try {
      await within((async () => {
        while (calls === 0) await new Promise((r) => setImmediate(r));
      })());
      assert.equal(calls, 1);
    } finally {
      gate.resolve(opusModule());
      await Promise.allSettled([first, second]);
      await a.close();
    }
  });
});

test("5.8: close natychmiast odrzuca oczekujaca inicjalizacje", async () => {
  const gate = deferred();
  await withFactories(() => gate.promise, () => Promise.resolve(opusModule()), async () => {
    const a = createWebVosAdapter();
    const pending = a.encodeCodec2(pcm, 0);
    await a.close();
    try {
      const error = await within(pending).then(() => null, (reason) => reason);
      assert.match(String(error), /zamkn|przerw/i);
    } finally {
      gate.resolve(codec2Module());
      await Promise.allSettled([pending]);
      await a.close();
    }
  });
});

test("5.8: pozno zaladowany modul nie zastepuje zasobu po close", async () => {
  const gate = deferred();
  let calls = 0;
  await withFactories(() => {
    calls += 1;
    return calls === 1 ? gate.promise : Promise.resolve(codec2Module());
  }, () => Promise.resolve(opusModule()), async () => {
    const a = createWebVosAdapter();
    const pending = a.encodeCodec2(pcm, 0);
    await a.close();
    gate.resolve(codec2Module());
    await Promise.allSettled([pending]);
    await a.encodeCodec2(pcm, 0);
    assert.equal(calls, 2);
    await a.close();
  });
});

test("5.8: blad inicjalizacji zwalnia ponowienie", async () => {
  let calls = 0;
  await withFactories(() => {
    calls += 1;
    return calls === 1
      ? Promise.reject(new Error("syntetyczny blad modulu"))
      : Promise.resolve(codec2Module());
  }, () => Promise.resolve(opusModule()), async () => {
    const a = createWebVosAdapter();
    await assert.rejects(a.encodeCodec2(pcm, 0), /syntetyczny blad modulu/);
    await a.encodeCodec2(pcm, 0);
    assert.equal(calls, 2);
    await a.close();
  });
});

test("5.8: sprawny modul jest ponownie uzywany po kolejnych wywolaniach", async () => {
  let calls = 0;
  await withFactories(() => {
    calls += 1;
    return Promise.resolve(codec2Module());
  }, () => Promise.resolve(opusModule()), async () => {
    const a = createWebVosAdapter();
    await a.encodeCodec2(pcm, 0);
    await a.decodeCodec2(bits, 0);
    assert.equal(calls, 1);
    await a.close();
  });
});
