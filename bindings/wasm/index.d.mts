export declare enum MediaKind {
  RAW = 'raw', PNG = 'png', JPEG = 'jpeg', HEIC = 'heic', WEBP = 'webp',
  WAV = 'wav', MOV = 'mov', AUDIO = 'audio', VIDEO = 'video',
}
export declare enum Codec {
  DEFAULT = 'default', UNCOMPRESSED = 'uncompressed', WEBP_LOSSLESS = 'webpLossless',
  DELTA_BROTLI6 = 'deltaBrotli6', BROTLI9 = 'brotli9',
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

type Track<K extends MediaKind> = { readonly kind: K; readonly input: string };
type Single<K extends MediaKind> = Track<K> & { readonly audio?: never };
type Video = Track<MediaKind.VIDEO> & { readonly audio: string };
type Exact = MediaKind.JPEG | MediaKind.HEIC | MediaKind.WEBP | MediaKind.WAV | MediaKind.MOV;
type Common = Codec.DEFAULT | Codec.UNCOMPRESSED;
type Options<C extends Codec = never> = {
  readonly codec?: Common | C;
  readonly receiver?: readonly ReceiverCodec[];
};

export type Media =
  | (Single<MediaKind.RAW> & Options)
  | (Single<MediaKind.PNG> & Options<Codec.WEBP_LOSSLESS | Codec.DELTA_BROTLI6>)
  | (Single<MediaKind.AUDIO | Exact> & Options<Codec.BROTLI9>)
  | (Single<MediaKind.VIDEO> & Options)
  | (Video & Options<Codec.BROTLI9>);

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
export interface WinkTransfer {
  compress(media: Media, options?: Options): Promise<TransferPacket>;
  compress(media: Single<MediaKind.PNG> & Options<Codec.WEBP_LOSSLESS | Codec.DELTA_BROTLI6>,
    options: Options<Codec.WEBP_LOSSLESS | Codec.DELTA_BROTLI6>): Promise<TransferPacket>;
  compress(media: (Single<MediaKind.AUDIO | Exact> | Video) & Options<Codec.BROTLI9>,
    options: Options<Codec.BROTLI9>): Promise<TransferPacket>;
  /** Lossy. Restoring this packet produces a JPEG derivative. */
  compressAsJpeg(media: Single<MediaKind.JPEG | MediaKind.HEIC | MediaKind.WEBP>,
    options: {readonly quality: number}): Promise<TransferPacket>;
  restore(packet: TransferPacket): Promise<Media>;
}
export declare function loadWinkTransfer(url: URL | string): Promise<WinkTransfer>;
