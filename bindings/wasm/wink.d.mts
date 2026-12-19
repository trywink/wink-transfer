export declare const Kind: Readonly<{ RAW: 0; PNG: 1; AUDIO: 2; VIDEO: 3 }>;
export type MediaKind = 0 | 1 | 2 | 3;
export type Media<T> =
  | { kind: 0 | 1 | 2; input: T; audio?: never }
  | { kind: 3; input: T; audio?: T };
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
  decompress(packet: string): Promise<{kind: MediaKind; main: string; audio?: string}>;
  pack(kind: MediaKind, input: Uint8Array, audio?: Uint8Array): OwnedBytes;
  unpack(packet: Uint8Array): Decoded;
}
export declare function loadWink(source: Response | BufferSource | WebAssembly.Module, imports?: WebAssembly.Imports): Promise<Wink>;
