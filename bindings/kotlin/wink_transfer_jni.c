#include <jni.h>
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
JNIEXPORT jint JNICALL Java_dev_trywink_transfer_NativeFiles_version(JNIEnv *e, jobject self) {
    (void)e; (void)self; return (jint)wt_version();
}
/* These arrays contain UTF-8 path text only, never media payloads. Rust owns I/O. */
JNIEXPORT jint JNICALL Java_dev_trywink_transfer_NativeFiles_encodePaths(JNIEnv *e, jobject self, jint kind, jint codec, jint supported, jbyteArray input, jbyteArray audio, jbyteArray output) {
    (void)self;
    if (!input || !output) { fail(e,"java/lang/NullPointerException","paths required"); return 0; }
    jsize il = (*e)->GetArrayLength(e,input), al = audio ? (*e)->GetArrayLength(e,audio) : 0, ol = (*e)->GetArrayLength(e,output);
    int32_t rc = 0;
    jbyte *i = NULL, *a = NULL, *o = NULL;
    if (il && !(i = snapshot(e,input,il))) goto done;
    if (al && !(a = snapshot(e,audio,al))) goto done;
    if (ol && !(o = snapshot(e,output,ol))) goto done;
    rc = wt_compress_file_with_codec((uint32_t)kind,(uint32_t)codec,(uint32_t)supported,(uint8_t *)i,(size_t)il,(uint8_t *)a,(size_t)al,(uint8_t *)o,(size_t)ol);
done:
    free(i); free(a); free(o); return (jint)rc;
}
JNIEXPORT jint JNICALL Java_dev_trywink_transfer_NativeFiles_decompressPaths(JNIEnv *e, jobject self, jbyteArray input, jbyteArray output, jlong max_output) {
    (void)self;
    if (!input || !output) { fail(e,"java/lang/NullPointerException","paths required"); return 0; }
    jsize il = (*e)->GetArrayLength(e,input), ol = (*e)->GetArrayLength(e,output);
    int32_t rc = 0;
    jbyte *i = NULL, *o = NULL; uint32_t kind = 0;
    if (il && !(i = snapshot(e,input,il))) goto done;
    if (ol && !(o = snapshot(e,output,ol))) goto done;
    rc = wt_decompress_file_with_limit((uint8_t *)i,(size_t)il,(uint8_t *)o,(size_t)ol,(uint64_t)max_output,&kind);
done:
    // Media kinds are nonnegative. Return errors separately as negative statuses.
    free(i); free(o); return rc ? -(jint)rc : (jint)kind;
}
