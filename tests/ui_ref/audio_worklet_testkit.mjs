import vm from "node:vm";

export function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}

export function compileWorklet(source, sampleRate = 8000) {
  let Processor = null;
  let activePort = null;
  class AudioWorkletProcessor {
    constructor() { this.port = activePort; }
  }
  vm.runInNewContext(source, {
    AudioWorkletProcessor,
    sampleRate,
    registerProcessor(name, ctor) {
      if (name !== "arkszept-pcm") throw new Error("nieoczekiwana nazwa procesora: " + name);
      Processor = ctor;
    },
  }, { filename: "arkszept_audio_worklet.js" });
  if (!Processor) throw new Error("worklet nie zarejestrowal procesora");
  return {
    create(port) {
      activePort = port;
      try { return new Processor(); } finally { activePort = null; }
    },
  };
}

export function makeAudioEnv(opts = {}) {
  const kit = {
    contexts: [], nodes: [], tracks: [], createdUrls: 0, revokedUrls: 0,
    modules: [], blobs: new Map(), outputs: [],
  };
  let compiled = null;
  let nextUrl = 0;

  function makeStream() {
    const track = { stopped: false, stop() { this.stopped = true; } };
    kit.tracks.push(track);
    return { getTracks: () => [track] };
  }

  class FakeAudioContext {
    constructor(options = {}) {
      this.requestedRate = options.sampleRate || null;
      if (opts.constructorError && this.requestedRate) {
        const error = new Error("syntetyczny blad konstruktora");
        error.name = opts.constructorError;
        throw error;
      }
      this.sampleRate = options.sampleRate || opts.deviceRate || 44100;
      if (opts.ignoreRate) this.sampleRate = opts.deviceRate || 48000;
      this.destination = {};
      this.closed = false;
      this.closeCalls = 0;
      this.audioWorklet = {
        addModule: async (url) => {
          const blob = kit.blobs.get(url);
          if (!blob) throw new Error("Blob URL workleta zostal za wczesnie zwolniony");
          const source = await blob.text();
          compiled = compileWorklet(source, this.sampleRate);
          this.compiled = compiled;
          kit.modules.push(source);
        },
      };
      kit.contexts.push(this);
    }
    createMediaStreamSource(stream) {
      this.stream = stream;
      const ctx = this;
      return {
        disconnected: false,
        connect() {
          if (opts.connectError && ctx.requestedRate) {
            const err = new Error("syntetyczny blad polaczenia");
            err.name = opts.connectError;
            throw err;
          }
        },
        disconnect() { this.disconnected = true; },
      };
    }
    async close() { this.closeCalls += 1; this.closed = true; }
  }

  class FakeAudioWorkletNode {
    constructor(ctx, name) {
      if (name !== "arkszept-pcm") throw new Error("zla nazwa workleta");
      if (!ctx.compiled) throw new Error("worklet nie zaladowany");
      const node = this;
      node.context = ctx;
      node.disconnected = false;
      const workletPort = {
        onmessage: null,
        postMessage(data) {
          queueMicrotask(() => {
            if (node.port.onmessage) node.port.onmessage({ data });
          });
        },
      };
      node.port = {
        onmessage: null,
        postMessage(data) {
          if (opts.noAck && data && data.type === "flush") return;
          queueMicrotask(() => {
            if (workletPort.onmessage) workletPort.onmessage({ data });
          });
        },
      };
      node.processor = ctx.compiled.create(workletPort);
      ctx.processorNode = node;
      kit.nodes.push(node);
    }
    connect() {}
    disconnect() { this.disconnected = true; }
  }

  class FakeMediaRecorder {
    static isTypeSupported() { return opts.mediaRecorder === true; }
    constructor() { this.state = "inactive"; }
    start() { this.state = "recording"; }
    stop() {
      this.state = "inactive";
      if (opts.recorderError) {
        queueMicrotask(() => {
          if (this.onerror) this.onerror({ error: new Error("syntetyczny blad rekordera") });
        });
        return;
      }
      if (opts.noRecorderStop) return;
      queueMicrotask(() => { if (this.onstop) this.onstop(); });
    }
  }

  const originals = new Map();
  function replace(key, value) {
    originals.set(key, Object.getOwnPropertyDescriptor(globalThis, key));
    Object.defineProperty(globalThis, key, { value, configurable: true, writable: true });
  }
  const urlCreate = Object.getOwnPropertyDescriptor(URL, "createObjectURL");
  const urlRevoke = Object.getOwnPropertyDescriptor(URL, "revokeObjectURL");

  kit.install = () => {
    replace("AudioContext", FakeAudioContext);
    replace("AudioWorkletNode", FakeAudioWorkletNode);
    replace("MediaRecorder", FakeMediaRecorder);
    replace("navigator", { mediaDevices: { getUserMedia: async () => {
      if (opts.gumGate) await opts.gumGate.promise;
      return makeStream();
    } } });
    Object.defineProperty(URL, "createObjectURL", { configurable: true, value(blob) {
      const url = "blob:worklet-test-" + (++nextUrl);
      kit.createdUrls += 1;
      kit.blobs.set(url, blob);
      return url;
    } });
    Object.defineProperty(URL, "revokeObjectURL", { configurable: true, value(url) {
      kit.revokedUrls += 1;
      kit.blobs.delete(url);
    } });
  };
  kit.restore = () => {
    for (const [key, desc] of originals) {
      if (desc) Object.defineProperty(globalThis, key, desc);
      else delete globalThis[key];
    }
    if (urlCreate) Object.defineProperty(URL, "createObjectURL", urlCreate);
    else delete URL.createObjectURL;
    if (urlRevoke) Object.defineProperty(URL, "revokeObjectURL", urlRevoke);
    else delete URL.revokeObjectURL;
  };
  kit.pump = (values) => {
    const ctx = [...kit.contexts].reverse().find((c) => c.processorNode && !c.closed);
    if (!ctx) throw new Error("brak aktywnego workleta");
    const frame = values instanceof Float32Array ? values : Float32Array.from(values);
    const output = new Float32Array(frame.length).fill(9);
    const keepGoing = ctx.processorNode.processor.process([[frame]], [[output]]);
    kit.outputs.push(output);
    return keepGoing;
  };
  return kit;
}
