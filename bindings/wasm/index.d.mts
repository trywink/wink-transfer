export declare enum MediaKind {
  RAW = 'raw', PNG = 'png', JPEG = 'jpeg', HEIC = 'heic', WEBP = 'webp',
  WAV = 'wav', MOV = 'mov', AUDIO = 'audio', VIDEO = 'video',
}
export declare enum Codec {
  DEFAULT = 'default', UNCOMPRESSED = 'uncompressed', WEBP_LOSSLESS = 'webpLossless',
  DELTA_BROTLI6 = 'deltaBrotli6', BROTLI9 = 'brotli9',
  PNG_EXACT = 'pngExact', DELTA_PCM = 'deltaPcm',
}
export type ReceiverCodec = Exclude<Codec, Codec.DEFAULT>;
export declare enum WinkErrorCode {
  INVALID = 'invalid', LIMIT = 'limit', UNSUPPORTED = 'unsupported', BUFFER = 'buffer',
  INTERNAL = 'internal', IO = 'io', EXISTS = 'exists', CODEC_UNAVAILABLE = 'codecUnavailable',
  NO_GAIN = 'noGain', UNKNOWN = 'unknown',
}
export declare class WinkError extends Error {
  constructor(code: WinkErrorCode);
  readonly code: WinkErrorCode;
}

export declare class TransferPacket {
  private constructor();
  private readonly brand;
  readonly name: string;
  static open(name: string): TransferPacket;
}

type Track<K extends MediaKind> = {
  readonly kind: K;
  readonly input: string;
  // Reject misplaced options even when the caller passes a variable or a spread.
  readonly codec?: never;
  readonly receiver?: never;
};
type Single<K extends MediaKind> = Track<K> & { readonly audio?: never };
type Video = Track<MediaKind.VIDEO> & { readonly audio: string };
type Exact = MediaKind.JPEG | MediaKind.HEIC | MediaKind.WEBP | MediaKind.WAV | MediaKind.MOV;
type Common = Codec.DEFAULT | Codec.UNCOMPRESSED;
type Options<C extends Codec = never> = {
  readonly codec?: Common | C;
  readonly receiver?: readonly ReceiverCodec[];
};

export type Media =
  | Single<MediaKind.RAW>
  | Single<MediaKind.PNG>
  | Single<MediaKind.AUDIO | Exact>
  | Single<MediaKind.VIDEO>
  | Video;

export declare const Media: {
  readonly raw: (input: string) => Track<MediaKind.RAW>;
  readonly png: (input: string) => Track<MediaKind.PNG>;
  readonly jpeg: (input: string) => Track<MediaKind.JPEG>;
  readonly heic: (input: string) => Track<MediaKind.HEIC>;
  readonly webp: (input: string) => Track<MediaKind.WEBP>;
  readonly wav: (input: string) => Track<MediaKind.WAV>;
  readonly mov: (input: string) => Track<MediaKind.MOV>;
  readonly audio: (input: string) => Track<MediaKind.AUDIO>;
  readonly video: {
    (input: string): Track<MediaKind.VIDEO>;
    (input: string, audio: string): Video;
  };
};
export interface ConversionCapabilities {
  readonly jpeg: boolean;
  readonly aac: boolean;
  readonly h264: boolean;
  readonly hevc: boolean;
}

export interface WinkTransfer {
  /** Browser encoder support for representative profiles. Actual inputs are checked separately. */
  capabilities(): Promise<ConversionCapabilities>;
  /** Compress a nonempty Blob up to 64 MiB into a WNKT1 packet in memory, without OPFS. */
  compressBlob(kind: MediaKind.RAW | MediaKind.PNG | MediaKind.AUDIO, blob: Blob, options?: Options): Promise<Blob>;
  compressBlob(kind: MediaKind.PNG, blob: Blob,
    options: Options<Codec.WEBP_LOSSLESS | Codec.DELTA_BROTLI6 | Codec.PNG_EXACT>): Promise<Blob>;
  compressBlob(kind: MediaKind.RAW | MediaKind.AUDIO, blob: Blob, options: Options<Codec.BROTLI9>): Promise<Blob>;
  compress(media: Media, options?: Options): Promise<TransferPacket>;
  compress(media: Single<MediaKind.PNG>,
    options: Options<Codec.WEBP_LOSSLESS | Codec.DELTA_BROTLI6 | Codec.PNG_EXACT>): Promise<TransferPacket>;
  compress(media: Single<MediaKind.WAV>,
    options: Options<Codec.BROTLI9 | Codec.DELTA_PCM>): Promise<TransferPacket>;
  compress(media: Single<MediaKind.RAW | MediaKind.AUDIO | Exact> | Video,
    options: Options<Codec.BROTLI9>): Promise<TransferPacket>;
  /** Lossy. Restoring this packet produces a JPEG derivative. */
  compressAsJpeg(media: Single<MediaKind.JPEG | MediaKind.HEIC | MediaKind.WEBP>,
    options: {readonly quality: number}): Promise<TransferPacket>;
  /** Lossy. Restores an M4A file containing AAC audio. */
  compressAsAac(media: Single<MediaKind.WAV>): Promise<TransferPacket>;
  /** Lossy. Restores an MP4 file with H.264 video and optional AAC audio. */
  compressAsH264(media: Single<MediaKind.MOV>): Promise<TransferPacket>;
  /** Lossy. Restores an MP4 file with HEVC video and optional AAC audio. */
  compressAsHevc(media: Single<MediaKind.MOV>): Promise<TransferPacket>;
  /**
   * Set maxOutputBytes for untrusted packets. Rejects with WinkErrorCode.LIMIT if the restored files
   * would take more bytes together. A larger declared size fails before any file is created.
   */
  restore(packet: TransferPacket, options?: { readonly maxOutputBytes?: number }): Promise<Media>;
}
export declare function loadWinkTransfer(url: URL | string): Promise<WinkTransfer>;
