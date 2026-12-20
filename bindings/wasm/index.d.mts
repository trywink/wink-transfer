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
type Common = 'auto' | 'original';
type Options<C extends string = never> = {
  readonly codec?: Common | C;
  readonly receiver?: readonly ReceiverCodec[];
};

export type Media =
  | (Single<'raw'> & Options)
  | (Single<'png'> & Options<'webpLossless' | 'deltaBrotli6'>)
  | (Single<'audio'> & Options<'brotli9'>)
  | (Single<'video'> & Options)
  | (Video & Options<'brotli9'>);

export declare const Media: {
  readonly raw: (input: string) => Track<'raw'>;
  readonly png: (input: string) => Track<'png'>;
  readonly audio: (input: string) => Track<'audio'>;
  readonly video: {
    (input: string): Track<'video'>;
    (input: string, audio: string): Video;
  };
};
export interface WinkTransfer {
  compress(media: Media): Promise<TransferPacket>;
  restore(packet: TransferPacket): Promise<Media>;
}
export declare function loadWinkTransfer(url: URL | string): Promise<WinkTransfer>;
