import type { ReceiverCodec } from './wink.mjs';
export { Codec, WinkError, type ReceiverCodec, type WinkErrorCode } from './wink.mjs';

export declare class TransferPacket {
  private constructor();
  private readonly brand;
  readonly name: string;
  static open(name: string): TransferPacket;
}

type Track<K extends string> = { readonly kind: K; readonly input: string };
type Single<K extends string> = Track<K> & { readonly audio?: never };
type Video = Track<'video'> & { readonly audio: string };
type Exact = 'jpeg' | 'heic' | 'webp' | 'wav' | 'mov';
type Common = 'auto' | 'original';
type Options<C extends string = never> = {
  readonly codec?: Common | C;
  readonly receiver?: readonly ReceiverCodec[];
};

export type Media =
  | (Single<'raw'> & Options)
  | (Single<'png'> & Options<'webpLossless' | 'deltaBrotli6'>)
  | (Single<'audio' | Exact> & Options<'brotli9'>)
  | (Single<'video'> & Options)
  | (Video & Options<'brotli9'>);

export declare const Media: {
  readonly raw: (input: string) => Track<'raw'>;
  readonly png: (input: string) => Track<'png'>;
  readonly jpeg: (input: string) => Track<'jpeg'>;
  readonly heic: (input: string) => Track<'heic'>;
  readonly webp: (input: string) => Track<'webp'>;
  readonly wav: (input: string) => Track<'wav'>;
  readonly mov: (input: string) => Track<'mov'>;
  readonly audio: (input: string) => Track<'audio'>;
  readonly video: {
    (input: string): Track<'video'>;
    (input: string, audio: string): Video;
  };
};
export interface WinkTransfer {
  compress(media: Media, options?: Options): Promise<TransferPacket>;
  compress(media: Single<'png'> & Options<'webpLossless' | 'deltaBrotli6'>,
    options: Options<'webpLossless' | 'deltaBrotli6'>): Promise<TransferPacket>;
  compress(media: (Single<'audio' | Exact> | Video) & Options<'brotli9'>,
    options: Options<'brotli9'>): Promise<TransferPacket>;
  /** Lossy. Restoring this packet produces a JPEG derivative. */
  compressAsJpeg(media: Single<'jpeg' | 'heic' | 'webp'>,
    options: {readonly quality: number}): Promise<TransferPacket>;
  restore(packet: TransferPacket): Promise<Media>;
}
export declare function loadWinkTransfer(url: URL | string): Promise<WinkTransfer>;
