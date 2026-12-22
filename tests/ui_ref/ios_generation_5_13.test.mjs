import { after, test } from "node:test";
import assert from "node:assert/strict";
import { registerHooks } from "node:module";

const FAULT_KEY = "__arkszeptIosGenerationFault5_13";
const hooks = registerHooks({
  load(url, context, nextLoad) {
    if (url.endsWith("/ios_state.js")) {
      const originalUrl = url + "?oryginal-5-13";
      return {
        format: "module",
        shortCircuit: true,
        source: `
          import { createIosPreviewState as makeOriginal } from ${JSON.stringify(originalUrl)};
          export * from ${JSON.stringify(originalUrl)};
          export function createIosPreviewState(...args) {
            const state = makeOriginal(...args);
            return new Proxy(state, {
              get(target, property) {
                const publications = {
                  publishProvisional: ["rejectProvisional", "staleProvisional"],
                  publishFinal: ["rejectFinal", "staleFinal"],
                  publishGray: ["rejectGray", "staleGray"],
                };
                if (publications[property]) {
                  const [rejectKey, staleKey] = publications[property];
                  return (...publicationArgs) => {
                    const fault = globalThis[${JSON.stringify(FAULT_KEY)}];
                    if (fault && fault[rejectKey]) return false;
                    if (fault && fault[staleKey]) target.beginPick();
                    return target[property](...publicationArgs);
                  };
                }
                const value = Reflect.get(target, property, target);
                return typeof value === "function" ? value.bind(target) : value;
              },
            });
          }
        `,
      };
    }
    return nextLoad(url, context);
  },
});
after(() => hooks.deregister());

const { createArkszeptLogic } = await import(
  "../src/arkadia_arkszept/arkszept_logic.js?generacje-ios-5-13"
);

function deferred() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}

async function waitFor(predicate, label) {
  const deadline = Date.now() + 5000;
  while (!predicate()) {
    if (Date.now() >= deadline) assert.fail("timeout: " + label);
    await new Promise((resolve) => setTimeout(resolve, 5));
  }
}

function decodedImage() {
  return { rgba: new Uint8Array([1, 2, 3, 255]), width: 1, height: 1 };
}

function fixture(options = {}) {
  const storage = new Map();
  storage.set("currentCharacter", "adal");
  storage.set("adal:arkszept.contacts", JSON.stringify([
    { name: "Boria", genitive: "borii", dative: "borii" },
  ]));
  const events = [];
  const statuses = [];
  const ios = options.ios || {
    async decodeImage() { return decodedImage(); },
    async encodeImage() { return new Uint8Array([1, 2, 3]); },
  };
  let logic;
  logic = createArkszeptLogic({
    ios,
    sendCommand: async () => {},
    printLine: () => {},
    storageGet: (key) => storage.has(key) ? storage.get(key) : null,
    storageSet: (key, value) => {
      if (options.storageSet) return options.storageSet(key, value);
      storage.set(key, String(value));
      return true;
    },
    storageRemove: (key) => { storage.delete(key); return true; },
    currentChar: () => "adal",
    setTimeoutFn: (cb, ms) => ({ cb, ms, dead: false }),
    clearTimeoutFn: (timer) => { if (timer) timer.dead = true; },
    randomBytes: (n) => globalThis.crypto.getRandomValues(new Uint8Array(n)),
    cryptoSubtle: globalThis.crypto.subtle,
    onEvent: (name, payload) => {
      events.push({ name, payload });
      if (name === "status") statuses.push(payload);
      if (options.onEvent) options.onEvent(name, payload, logic);
    },
  });
  logic.init();
  return { logic, storage, events, statuses, ios };
}

async function withFault(fault, fn) {
  globalThis[FAULT_KEY] = fault;
  try {
    return await fn();
  } finally {
    delete globalThis[FAULT_KEY];
  }
}

function clearObserved(ui) {
  ui.events.length = 0;
  ui.statuses.length = 0;
}

test("5.13 kontrola: stary decode nie zmienia statusu ani zdarzen nowego picku", async () => {
  const decode = deferred();
  let decodeCalls = 0;
  const ui = fixture({ ios: {
    decodeImage() {
      decodeCalls += 1;
      return decodeCalls === 1 ? decode.promise : Promise.resolve(decodedImage());
    },
    async encodeImage() { return new Uint8Array([1, 2, 3]); },
  } });
  const first = ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "pierwszy.webp");
  await waitFor(() => decodeCalls === 1, "pierwszy decode");
  const second = ui.logic.imageProcessFile("Boria", new Uint8Array([2]), "drugi.webp");
  await waitFor(() => decodeCalls === 2, "drugi decode");
  assert.equal((await second).ok, true);
  clearObserved(ui);
  decode.reject(new Error("kontrolowany blad starego decode"));
  assert.deepEqual(await first, { ok: false, reason: "przerwane" });
  assert.equal(ui.events.length, 0);
  assert.equal(ui.statuses.length, 0);
});

test("5.13 kontrola: stary encode nie zmienia statusu ani zdarzen nowego picku", async () => {
  const encode = deferred();
  let encodeCalls = 0;
  const ui = fixture({ ios: {
    async decodeImage() { return decodedImage(); },
    encodeImage() {
      encodeCalls += 1;
      return encodeCalls === 1 ? encode.promise : Promise.resolve(new Uint8Array([1, 2, 3]));
    },
  } });
  const first = ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "pierwszy.webp");
  await waitFor(() => encodeCalls === 1, "pierwszy encode");
  const second = ui.logic.imageProcessFile("Boria", new Uint8Array([2]), "drugi.webp");
  await waitFor(() => encodeCalls === 2, "drugi encode");
  assert.equal((await second).ok, true);
  clearObserved(ui);
  encode.reject(new Error("kontrolowany blad starego encode"));
  assert.deepEqual(await first, { ok: false, reason: "przerwane" });
  assert.equal(ui.events.length, 0);
  assert.equal(ui.statuses.length, 0);
});

test("5.13: odrzucona prowizorka nie emituje podgladu ani nie startuje finalu", async () => {
  const quick = deferred();
  let quickCalls = 0;
  let finalCalls = 0;
  const ui = fixture({ ios: {
    async decodeImage() { return decodedImage(); },
    encodeImage(decoded, maxDim, quality, format) {
      if (format === 0) {
        quickCalls += 1;
        return quick.promise;
      }
      finalCalls += 1;
      return Promise.resolve(new Uint8Array([1, 2, 3]));
    },
  } });
  ui.logic.getContact("Boria").machine.peerCaps = 4;
  const pending = ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.avif");
  await waitFor(() => quickCalls === 1, "szybka prowizorka");
  clearObserved(ui);
  const result = await withFault({ rejectProvisional: true }, async () => {
    quick.resolve(new Uint8Array([1, 2, 3]));
    return pending;
  });
  assert.deepEqual(result, { ok: false, reason: "przerwane" });
  assert.equal(finalCalls, 0);
  assert.equal(ui.events.length, 0);
  assert.equal(ui.statuses.length, 0);
});

test("5.13: odrzucony final konczy sie bledem kompresji, nie sukcesem", async () => {
  const encode = deferred();
  let encodeCalls = 0;
  const ui = fixture({ ios: {
    async decodeImage() { return decodedImage(); },
    encodeImage() { encodeCalls += 1; return encode.promise; },
  } });
  const pending = ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp");
  await waitFor(() => encodeCalls === 1, "final");
  clearObserved(ui);
  const result = await withFault({ rejectFinal: true }, async () => {
    encode.resolve(new Uint8Array([1, 2, 3]));
    return pending;
  });
  assert.deepEqual(result, { ok: false, reason: "błąd kompresji" });
  assert.equal(ui.logic.imagePreview(), null);
  assert.equal(ui.logic.iosEncoding(), false);
  assert.equal(ui.events.filter((event) => event.name === "processing").length, 1);
  assert.equal(ui.statuses.at(-1).text, "Błąd kompresji obrazu");
});

test("5.13: odrzucone przeliczenie szarosci nie zapisuje preferencji", async () => {
  const encode = deferred();
  let blockEncode = false;
  let encodeCalls = 0;
  let grayWrites = 0;
  const ui = fixture({
    ios: {
      async decodeImage() { return decodedImage(); },
      encodeImage() {
        encodeCalls += 1;
        return blockEncode ? encode.promise : Promise.resolve(new Uint8Array([1, 2, 3]));
      },
    },
    storageSet(key, value) {
      if (key === "adal:arkszept.v3.ios.gray") grayWrites += 1;
      return true;
    },
  });
  assert.equal((await ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp")).ok, true);
  blockEncode = true;
  const pending = ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp", {
    rescale: true,
    gray: true,
  });
  await waitFor(() => encodeCalls === 2, "przeliczenie szarosci");
  clearObserved(ui);
  const result = await withFault({ rejectGray: true }, async () => {
    encode.resolve(new Uint8Array([1, 2, 3]));
    return pending;
  });
  assert.deepEqual(result, { ok: false, reason: "błąd kompresji" });
  assert.equal(grayWrites, 0);
  assert.equal(ui.logic.imageCanSend(), true);
  assert.equal(ui.statuses.at(-1).text, "Błąd kompresji obrazu");
});

test("5.13: odrzucony stary final nie wywoluje globalnych skutkow", async () => {
  const encode = deferred();
  let encodeCalls = 0;
  const ui = fixture({ ios: {
    async decodeImage() { return decodedImage(); },
    encodeImage() { encodeCalls += 1; return encode.promise; },
  } });
  const pending = ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp");
  await waitFor(() => encodeCalls === 1, "final przed uniewaznieniem");
  clearObserved(ui);
  const result = await withFault({ staleFinal: true }, async () => {
    encode.resolve(new Uint8Array([1, 2, 3]));
    return pending;
  });
  assert.deepEqual(result, { ok: false, reason: "przerwane" });
  assert.equal(ui.events.length, 0);
  assert.equal(ui.statuses.length, 0);
});

test("5.13: gotowe przeliczenie szarosci publikuje sie dopiero po zapisie", async () => {
  const trace = [];
  const ui = fixture({
    onEvent(name, payload, logic) {
      if (name === "processing" && !logic.iosEncoding()) trace.push("ready");
    },
    storageSet(key, value) {
      if (key === "adal:arkszept.v3.ios.gray") trace.push("save");
      return true;
    },
  });
  assert.equal((await ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp")).ok, true);
  trace.length = 0;
  const result = await ui.logic.imageProcessFile("Boria", new Uint8Array([1]), "obraz.webp", {
    rescale: true,
    gray: true,
  });
  assert.equal(result.ok, true);
  assert.deepEqual(trace, ["save", "ready"]);
});
