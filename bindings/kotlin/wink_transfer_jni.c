#include <jni.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include "wink_transfer.h"

static void fail(JNIEnv *e, const char *type, const char *message) {
    if ((*e)->ExceptionCheck(e)) return;
    jclass c = (*e)->FindClass(e, type);
    if (c) (*e)->ThrowNew(e, c, message);
}
// A JVM can pin a mutable array. Copy before lending immutable slices to Rust.
static jbyte *snapshot(JNIEnv *e, jbyteArray input, jsize len) {
    jbyte *copy = malloc((size_t)len);
    if (!copy) {
        fail(e, "java/lang/OutOfMemoryError", "Wink Transfer input allocation failed");
        return NULL;
    }
    (*e)->GetByteArrayRegion(e, input, 0, len, copy);
    if ((*e)->ExceptionCheck(e)) { free(copy); return NULL; }
    return copy;
}
static void status(JNIEnv *e, int32_t code) {
    if (code == 8) {
        fail(e, "dev/trywink/transfer/WinkTransfer$CodecUnavailable", "Codec unavailable for this input or receiver");
        return;
    }
    if (code == 9) {
        fail(e, "dev/trywink/transfer/WinkTransfer$NoGain", "Selected codec did not reduce the payload");
        return;
    }
    char message[64];
    snprintf(message, sizeof(message), "wink-transfer status %d", (int)code);
    fail(e, "java/lang/IllegalArgumentException", message);
}
static jbyteArray array(JNIEnv *e, WtBuffer *b) {
    if (b->len > INT_MAX || (b->len && !b->data)) {
        fail(e, "java/lang/IllegalStateException", "Invalid or oversized native buffer");
        return NULL;
    }
    jbyteArray a = (*e)->NewByteArray(e, (jsize)b->len);
    if (a && b->len) (*e)->SetByteArrayRegion(e, a, 0, (jsize)b->len, (jbyte *)b->data);
    return (*e)->ExceptionCheck(e) ? NULL : a;
}
JNIEXPORT jint JNICALL Java_dev_trywink_transfer_WinkTransfer_version(JNIEnv *e, jobject self) {
    (void)e; (void)self; return (jint)wt_version();
}
JNIEXPORT jbyteArray JNICALL Java_dev_trywink_transfer_WinkTransfer_encodeArray(JNIEnv *e, jclass self, jint kind, jint codec, jint supported, jbyteArray input, jbyteArray audio) {
    (void)self;
    WtBuffer out = {0}; jbyte *i = NULL, *a = NULL; jbyteArray result = NULL;
    if (!input || !audio) { fail(e,"java/lang/NullPointerException","input and audio are required"); return NULL; }
    jsize il = (*e)->GetArrayLength(e,input), al = (*e)->GetArrayLength(e,audio);
    if ((*e)->ExceptionCheck(e)) goto done;
    if ((size_t)il + (size_t)al > 67108864u) { status(e,2); goto done; }
    if (il) { i = snapshot(e,input,il); if (!i) goto done; }
    if (al) { a = snapshot(e,audio,al); if (!a) goto done; }
    int32_t rc = wt_pack_with_codec((uint32_t)kind,(uint32_t)codec,(uint32_t)supported,(uint8_t *)i,(size_t)il,(uint8_t *)a,(size_t)al,&out);
    if (rc) status(e,rc); else result = array(e,&out);
done:
    free(a);
    free(i);
    wt_free(&out); return result;
}
JNIEXPORT jbyteArray JNICALL Java_dev_trywink_transfer_WinkTransfer_pack(JNIEnv *e, jclass self, jint kind, jbyteArray input, jbyteArray audio) {
    return Java_dev_trywink_transfer_WinkTransfer_encodeArray(e, self, kind, WT_CODEC_AUTO, WT_SUPPORT_ALL, input, audio);
}
JNIEXPORT jobject JNICALL Java_dev_trywink_transfer_WinkTransfer_unpack(JNIEnv *e, jclass self, jbyteArray packet) {
    (void)self;
    WtBuffer main = {0}, audio = {0}; uint32_t kind = 0;
    jbyte *p = NULL; jobject result = NULL;
    if (!packet) { fail(e,"java/lang/NullPointerException","packet is required"); return NULL; }
    jsize n = (*e)->GetArrayLength(e,packet);
    if ((*e)->ExceptionCheck(e)) goto done;
    if (n > 67108900) { status(e,2); goto done; }
    if (n) { p = snapshot(e,packet,n); if (!p) goto done; }
    int32_t rc = wt_unpack((uint8_t *)p,(size_t)n,&kind,&main,&audio);
    if (rc) { status(e,rc); goto done; }
    jbyteArray m = array(e,&main); if (!m) goto done;
    jbyteArray a = array(e,&audio); if (!a) goto done;
    jclass c = (*e)->FindClass(e,"dev/trywink/transfer/WinkTransfer$Packet"); if (!c) goto done;
    jmethodID ctor = (*e)->GetMethodID(e,c,"<init>","(I[B[B)V"); if (!ctor) goto done;
    result = (*e)->NewObject(e,c,ctor,(jint)kind,m,a);
done:
    free(p);
    wt_free(&main); wt_free(&audio); return result;
}

/* These arrays contain UTF-8 path text only, never media payloads. Rust owns I/O. */
JNIEXPORT void JNICALL Java_dev_trywink_transfer_WinkTransfer_encodePaths(JNIEnv *e, jclass self, jint kind, jint codec, jint supported, jbyteArray input, jbyteArray audio, jbyteArray output) {
    (void)self;
    if (!input || !output) { fail(e,"java/lang/NullPointerException","paths required"); return; }
    jsize il = (*e)->GetArrayLength(e,input), al = audio ? (*e)->GetArrayLength(e,audio) : 0, ol = (*e)->GetArrayLength(e,output);
    jbyte *i = NULL, *a = NULL, *o = NULL;
    if (il && !(i = snapshot(e,input,il))) goto done;
    if (al && !(a = snapshot(e,audio,al))) goto done;
    if (ol && !(o = snapshot(e,output,ol))) goto done;
    int32_t rc = wt_compress_file_with_codec((uint32_t)kind,(uint32_t)codec,(uint32_t)supported,(uint8_t *)i,(size_t)il,(uint8_t *)a,(size_t)al,(uint8_t *)o,(size_t)ol);
    if (rc) status(e,rc);
done:
    free(i); free(a); free(o);
}
JNIEXPORT void JNICALL Java_dev_trywink_transfer_WinkTransfer_compressPaths(JNIEnv *e, jclass self, jint kind, jbyteArray input, jbyteArray audio, jbyteArray output) {
    Java_dev_trywink_transfer_WinkTransfer_encodePaths(e, self, kind, WT_CODEC_AUTO, WT_SUPPORT_ALL, input, audio, output);
}
JNIEXPORT jint JNICALL Java_dev_trywink_transfer_WinkTransfer_decompressPaths(JNIEnv *e, jclass self, jbyteArray input, jbyteArray output) {
    (void)self;
    if (!input || !output) { fail(e,"java/lang/NullPointerException","paths required"); return 0; }
    jsize il = (*e)->GetArrayLength(e,input), ol = (*e)->GetArrayLength(e,output);
    jbyte *i = NULL, *o = NULL; uint32_t kind = 0;
    if (il && !(i = snapshot(e,input,il))) goto done;
    if (ol && !(o = snapshot(e,output,ol))) goto done;
    int32_t rc = wt_decompress_file((uint8_t *)i,(size_t)il,(uint8_t *)o,(size_t)ol,&kind);
    if (rc) status(e,rc);
done:
    free(i); free(o); return (jint)kind;
}

JNIEXPORT jbyteArray JNICALL Java_dev_trywink_transfer_WinkTransfer_encodeDirect(JNIEnv *e, jclass self, jint kind, jint codec, jint supported, jobject input, jobject audio) {
    (void)self;
    if (!input) { fail(e,"java/lang/NullPointerException","input required"); return NULL; }
    jlong il = (*e)->GetDirectBufferCapacity(e,input), al = audio ? (*e)->GetDirectBufferCapacity(e,audio) : 0;
    void *i = (*e)->GetDirectBufferAddress(e,input), *a = audio ? (*e)->GetDirectBufferAddress(e,audio) : NULL;
    if (il < 0 || al < 0 || il > 67108864 || al > 67108864 || il + al > 67108864 || (il && !i) || (al && !a)) {
        fail(e,"java/lang/IllegalArgumentException","Invalid direct buffers"); return NULL;
    }
    WtBuffer out = {0};
    int32_t rc = wt_pack_with_codec((uint32_t)kind,(uint32_t)codec,(uint32_t)supported,i,(size_t)il,a,(size_t)al,&out);
    jbyteArray result = NULL;
    if (rc) status(e,rc); else result = array(e,&out);
    wt_free(&out); return result;
}
JNIEXPORT jbyteArray JNICALL Java_dev_trywink_transfer_WinkTransfer_compressDirect(JNIEnv *e, jclass self, jint kind, jobject input, jobject audio) {
    return Java_dev_trywink_transfer_WinkTransfer_encodeDirect(e, self, kind, WT_CODEC_AUTO, WT_SUPPORT_ALL, input, audio);
}
