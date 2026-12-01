import { deflateSync, inflateSync } from "node:zlib";
import { MAX_EDGE } from "./kinds.ts";

const SIGNATURE = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]);
const text = new TextEncoder();

function crc32(data: Uint8Array): number {
  let crc = 0xffffffff;
  for (const byte of data) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) {
      crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function dimensions(width: number, height: number) {
  // Bound allocations before inflating, including malicious IHDR values.
  if (
    !Number.isInteger(width) || !Number.isInteger(height) || width < 1 ||
    height < 1 ||
    width > 0x7fffffff || height > 0x7fffffff || width * height > MAX_EDGE ** 2
  ) {
    throw new Error("PNG dimensions exceed decoder allocation limit");
  }
}

function paeth(a: number, b: number, c: number): number {
  const p = a + b - c;
  const x = Math.abs(p - a), y = Math.abs(p - b), z = Math.abs(p - c);
  return x <= y && x <= z ? a : y <= z ? b : c;
}

// Keep validation failures as rejected promises, as required by the shared API.
// deno-lint-ignore require-await
export async function decodePng(data: Uint8Array): Promise<{
  width: number;
  height: number;
  rgba: Uint8Array;
}> {
  if (!SIGNATURE.every((byte, i) => data[i] === byte)) {
    throw new Error("Invalid PNG signature");
  }
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  let offset = 8, width = 0, height = 0, channels = 0;
  let ended = false, idatEnded = false, palette = false;
  const parts: Uint8Array[] = [];
  while (offset < data.length) {
    if (data.length - offset < 12) throw new Error("Truncated PNG chunk");
    const length = view.getUint32(offset);
    if (length > data.length - offset - 12) {
      throw new Error("Truncated PNG data");
    }
    const type = new TextDecoder().decode(
      data.subarray(offset + 4, offset + 8),
    );
    if (!/^[A-Za-z]{2}[A-Z][A-Za-z]$/.test(type)) {
      throw new Error("Invalid PNG chunk type");
    }
    const chunk = data.subarray(offset + 8, offset + 8 + length);
    if (
      crc32(data.subarray(offset + 4, offset + 8 + length)) !==
        view.getUint32(offset + 8 + length)
    ) {
      throw new Error("PNG CRC mismatch");
    }
    if (offset === 8 && type !== "IHDR") throw new Error("Missing first IHDR");
    if (type === "IHDR") {
      if (offset !== 8 || length !== 13) throw new Error("Invalid IHDR");
      width = view.getUint32(offset + 8);
      height = view.getUint32(offset + 12);
      dimensions(width, height);
      if (
        chunk[8] !== 8 || ![2, 6].includes(chunk[9]) || chunk[10] !== 0 ||
        chunk[11] !== 0 || chunk[12] !== 0
      ) throw new Error("Unsupported PNG format");
      channels = chunk[9] === 2 ? 3 : 4;
    } else if (type === "tRNS") {
      throw new Error("tRNS is unsupported");
    } else if (type === "PLTE") {
      if (
        palette || parts.length || length === 0 || length > 768 ||
        length % 3 !== 0
      ) {
        throw new Error("Invalid PLTE");
      }
      palette = true;
    } else if (type === "IDAT") {
      if (idatEnded) throw new Error("Nonconsecutive IDAT");
      parts.push(chunk);
    } else if (type === "IEND") {
      if (length !== 0 || parts.length === 0 || offset + 12 !== data.length) {
        throw new Error("Invalid IEND or trailing data");
      }
      ended = true;
      break;
    } else {
      if (parts.length) idatEnded = true;
      if ((data[offset + 4] & 32) === 0) {
        throw new Error("Unknown critical chunk");
      }
    }
    offset += length + 12;
  }
  if (!ended) throw new Error("Missing IEND");
  const compressed = new Uint8Array(
    parts.reduce((sum, part) => sum + part.length, 0),
  );
  let at = 0;
  for (const part of parts) {
    compressed.set(part, at);
    at += part.length;
  }
  const stride = width * channels;
  const expected = (stride + 1) * height;
  // Deno's node typings omit the info:true overload supported by its runtime.
  const inflated = inflateSync(compressed, {
    maxOutputLength: expected,
    info: true,
  }) as unknown as {
    buffer: Uint8Array;
    engine: { bytesWritten: number };
  };
  const raw = inflated.buffer;
  if (
    raw.length !== expected ||
    inflated.engine.bytesWritten !== compressed.length
  ) {
    throw new Error("PNG data length mismatch");
  }
  const pixels = new Uint8Array(stride * height);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    if (filter > 4) throw new Error("Invalid PNG row filter");
    for (let x = 0; x < stride; x++) {
      const i = y * stride + x;
      const left = x >= channels ? pixels[i - channels] : 0;
      const up = y > 0 ? pixels[i - stride] : 0;
      const diagonal = y > 0 && x >= channels
        ? pixels[i - stride - channels]
        : 0;
      const predictor = [
        0,
        left,
        up,
        Math.floor((left + up) / 2),
        paeth(left, up, diagonal),
      ][filter];
      pixels[i] = raw[y * (stride + 1) + 1 + x] + predictor;
    }
  }
  const rgba = new Uint8Array(width * height * 4);
  for (let i = 0; i < width * height; i++) {
    rgba.set(pixels.subarray(i * channels, i * channels + 3), i * 4);
    rgba[i * 4 + 3] = channels === 4 ? pixels[i * 4 + 3] : 255;
  }
  return { width, height, rgba };
}

function chunk(type: string, payload: Uint8Array): Uint8Array {
  const result = new Uint8Array(payload.length + 12);
  const view = new DataView(result.buffer);
  view.setUint32(0, payload.length);
  result.set(text.encode(type), 4);
  result.set(payload, 8);
  view.setUint32(
    payload.length + 8,
    crc32(result.subarray(4, payload.length + 8)),
  );
  return result;
}

// deno-lint-ignore require-await
export async function encodePng(
  width: number,
  height: number,
  rgba: Uint8Array,
): Promise<Uint8Array> {
  dimensions(width, height);
  if (rgba.length !== width * height * 4) {
    throw new Error("RGBA length mismatch");
  }
  const header = new Uint8Array(13);
  const view = new DataView(header.buffer);
  view.setUint32(0, width);
  view.setUint32(4, height);
  header[8] = 8;
  header[9] = 6;
  const raw = new Uint8Array((width * 4 + 1) * height);
  for (let y = 0; y < height; y++) {
    raw.set(
      rgba.subarray(y * width * 4, (y + 1) * width * 4),
      y * (width * 4 + 1) + 1,
    );
  }
  const parts = [
    SIGNATURE,
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(raw)),
    chunk("IEND", new Uint8Array()),
  ];
  const result = new Uint8Array(
    parts.reduce((sum, part) => sum + part.length, 0),
  );
  let offset = 0;
  for (const part of parts) {
    result.set(part, offset);
    offset += part.length;
  }
  return result;
}
