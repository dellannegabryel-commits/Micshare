/*
 * Wrapper JNI mínimo do libopus para o app Android.
 *
 * Regras do contrato, todas deliberadas:
 *  - zero alocação: quem reserva as buffers é o Kotlin (arrays JVM);
 *  - zero referência global, zero JNIEnv guardada — nada para vazar;
 *  - `nativeClose` libera o handle recebido e NUNCA pode ser chamado duas vezes
 *    com o mesmo valor: o C recebe o ponteiro por valor e não tem como anulá-lo
 *    na JVM. A idempotência pertence ao Kotlin, que zera o handle antes de
 *    chamar (ver `OpusEncoder.close()`);
 *  - `nativeEncode` devolve o código cru do libopus (<0 = erro), quem decide
 *    o que fazer com o erro é o Kotlin.
 *
 * Um crash nativo derruba o processo e o serviço de foreground junto, então a
 * superfície aqui é do tamanho mínimo: quatro funções, nenhuma lógica de áudio.
 */
#include <jni.h>
#include <opus.h>

/* O handle vive no Kotlin como um jlong opaco. */
JNIEXPORT jlong JNICALL
Java_com_micshare_audio_OpusEncoder_nativeCreate(JNIEnv *env, jobject thiz, jint sample_rate,
                                                 jint channels, jint application, jint bitrate,
                                                 jint complexity) {
  (void) thiz;
  int err = OPUS_OK;
  OpusEncoder *enc = opus_encoder_create(sample_rate, channels, application, &err);
  if (enc == NULL || err != OPUS_OK) {
    if (env && err != OPUS_OK) {
      (*env)->ThrowNew(env, (*env)->FindClass(env, "java/lang/IllegalStateException"),
                       "opus_encoder_create falhou");
    }
    return 0;
  }
  if (bitrate > 0) {
    opus_encoder_ctl(enc, OPUS_SET_BITRATE(bitrate));
  }
  /* 1..10; fora disso o libopus responde OPUS_BAD_ARG e ignoramos (default). */
  if (complexity >= 1 && complexity <= 10) {
    opus_encoder_ctl(enc, OPUS_SET_COMPLEXITY(complexity));
  }
  /* Mono forçado: um canal estéreo vazando aqui quebraria o `payload_len`. */
  opus_encoder_ctl(enc, OPUS_SET_FORCE_CHANNELS(1));
  /* DTX ligado produz pacote de 0 ou 1 byte — o header rejeita payload_len 0. */
  opus_encoder_ctl(enc, OPUS_SET_DTX(0));
  opus_encoder_ctl(enc, OPUS_SET_INBAND_FEC(0));
  return (jlong) (intptr_t) enc;
}

JNIEXPORT jint JNICALL
Java_com_micshare_audio_OpusEncoder_nativeEncode(JNIEnv *env, jobject thiz, jlong handle,
                                                 jshortArray pcm, jbyteArray out) {
  (void) thiz;
  if (handle == 0) {
    return OPUS_BAD_ARG;
  }
  jsize samples = (*env)->GetArrayLength(env, pcm);
  jsize capacity = (*env)->GetArrayLength(env, out);
  if (samples <= 0 || capacity <= 0) {
    return OPUS_BAD_ARG;
  }

  jshort *pcm_ptr = (*env)->GetShortArrayElements(env, pcm, NULL);
  if (pcm_ptr == NULL) {
    return OPUS_ALLOC_FAIL;
  }
  jbyte *out_ptr = (*env)->GetByteArrayElements(env, out, NULL);
  if (out_ptr == NULL) {
    /* Sem buffer de saída: devolve o array de entrada sem escrevê-lo. */
    (*env)->ReleaseShortArrayElements(env, pcm, pcm_ptr, JNI_ABORT);
    return OPUS_ALLOC_FAIL;
  }

  /* `samples` são amostras por canal (mono), exatamente como opus_encode pede. */
  int written = opus_encode((OpusEncoder *) (intptr_t) handle, (opus_int16 *) pcm_ptr, samples,
                            (unsigned char *) out_ptr, (opus_int32) capacity);

  /* 0 = copia de volta (só lemos); JNI_ABORT evita um write-back inútil. */
  (*env)->ReleaseByteArrayElements(env, out, out_ptr, 0);
  (*env)->ReleaseShortArrayElements(env, pcm, pcm_ptr, JNI_ABORT);
  return (jint) written;
}

JNIEXPORT void JNICALL
Java_com_micshare_audio_OpusEncoder_nativeClose(JNIEnv *env, jobject thiz, jlong handle) {
  (void) env;
  (void) thiz;
  if (handle == 0) {
    return; /* handle já zerado pelo Kotlin: nada a liberar */
  }
  opus_encoder_destroy((OpusEncoder *) (intptr_t) handle);
}

JNIEXPORT jstring JNICALL
Java_com_micshare_audio_OpusEncoder_nativeVersion(JNIEnv *env, jobject thiz) {
  (void) thiz;
  return (*env)->NewStringUTF(env, opus_get_version_string());
}
