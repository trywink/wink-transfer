export declare const Kind: Readonly<{ RAW: 0; PNG: 1; AUDIO: 2; VIDEO: 3; JPEG: 4; HEIC: 5; WEBP: 6; WAV: 7; MOV: 8 }>;
export type MediaKind = typeof Kind[keyof typeof Kind];
export declare const Codec: Readonly<{
  DEFAULT: 'default'; UNCOMPRESSED: 'uncompressed'; WEBP_LOSSLESS: 'webpLossless';
  DELTA_BROTLI6: 'deltaBrotli6'; BROTLI9: 'brotli9';
  PNG_EXACT: 'pngExact'; DELTA_PCM: 'deltaPcm';
}>;
export type Codec = typeof Codec[keyof typeof Codec];
export type ReceiverCodec = Exclude<Codec, 'default'>;
type CommonCodec = 'default' | 'uncompressed';
/** Prepared tracks only. Brotli on video applies to the separate audio track. */
export type Media<T> = {
  input: T;
  /** Omit to allow every WNKT1 codec. An empty list permits none. */
  receiver?: readonly ReceiverCodec[];
} & (
  | { kind: 0; audio?: never; codec?: CommonCodec | 'brotli9' }
  | { kind: 1; audio?: never; codec?: CommonCodec | 'webpLossless' | 'deltaBrotli6' | 'pngExact' }
  | { kind: 7; audio?: never; codec?: CommonCodec | 'brotli9' | 'deltaPcm' }
  | { kind: 2 | 4 | 5 | 6 | 8; audio?: never; codec?: CommonCodec | 'brotli9' }
  | { kind: 3; audio?: T; codec?: CommonCodec }
  | { kind: 3; audio: T; codec: CommonCodec | 'brotli9' }
);
export type WinkErrorCode = 'invalid' | 'limit' | 'unsupported' | 'buffer' | 'internal'
  | 'io' | 'exists' | 'codecUnavailable' | 'noGain' | 'unknown';
export declare class WinkError extends Error {
  constructor(code: WinkErrorCode);
  readonly code: WinkErrorCode;
}
export declare const MAX_PAYLOAD_BYTES: 67108864;
/** Independent copy of the decoded or packed bytes, safe for Blob and Response. */
export type OwnedBytes = Uint8Array & { readonly buffer: ArrayBuffer };
export interface Decoded { kind: MediaKind; main: OwnedBytes; audio: OwnedBytes; }
export type WasmHandle = object & {readonly __wasmHandle: unique symbol};
export declare class Wink {
  compress(media: Media<Uint8Array> | Media<WasmHandle>): OwnedBytes;
  compress(media: Media<string>): Promise<string>;
  allocate(size: number): WasmHandle;
  view(handle: WasmHandle): Uint8Array;
  release(handle: WasmHandle): void;
  compress(kind: MediaKind, input: Uint8Array, audio?: Uint8Array): OwnedBytes;
  compress(kind: MediaKind, input: WasmHandle, audio?: WasmHandle): OwnedBytes;
  decompress(packet: Uint8Array): Decoded;
  constructor(instance: WebAssembly.Instance);
  compress(kind: MediaKind, input: string, audio?: string): Promise<string>;
  decompress(packet: string, maxOutputBytes?: number): Promise<{kind: MediaKind; main: string; audio?: string}>;
  pack(kind: MediaKind, input: Uint8Array, audio?: Uint8Array): OwnedBytes;
  unpack(packet: Uint8Array): Decoded;
}
export declare function loadWink(source: Response | BufferSource | WebAssembly.Module, imports?: WebAssembly.Imports): Promise<Wink>;
