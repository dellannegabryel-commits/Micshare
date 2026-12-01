package com.micshare

import android.content.Context
import com.micshare.data.SettingsStore
import com.micshare.network.BeaconListener
import com.micshare.network.ControlClient

/**
 * Container de dependências do app (injeção manual, sem framework).
 *
 * Mantém uma única instância do cliente WebSocket — o `HttpClient` do Ktor
 * possui seu próprio pool de conexões e não deve ser recriado por tela.
 */
class AppContainer(context: Context) {

    private val appContext = context.applicationContext

    /** Preferências persistidas. */
    val settings = SettingsStore(appContext)

    /** Cliente do canal de controle WebSocket. */
    val controlClient = ControlClient()

    /** Escuta do beacon de descoberta. */
    val beaconListener = BeaconListener(appContext)

    /**
     * Probe do codec Opus (roda uma vez por processo, com cache no DataStore).
     * É ele que decide se Opus aparece no seletor — nunca a presença da API.
     */
    val codecProbe = com.micshare.audio.CodecProbe()
}
