package com.h59.h59.push

import com.oudmon.ble.base.communication.CommandHandle
import com.oudmon.ble.base.communication.ICommandResponse
import com.oudmon.ble.base.communication.req.SetANCSReq
import com.oudmon.ble.base.communication.rsp.BaseRspCmd
import com.oudmon.ble.base.util.MessPushUtil

/**
 * The ONLY String ever handed to the band bridge. It is a compile-time constant,
 * so notification text, SMS bodies, caller numbers and package names cannot flow
 * into the BLE transport. `MessPushUtil.pushMsg` returns early for an empty string,
 * hence the non-empty value (plan §2).
 */
object HapticPayload {
    const val VALUE = "h59"
}

interface BandHapticBridge {
    /** [payload] must always equal [HapticPayload.VALUE]; enforced at the call funnel. */
    fun push(type: Int, payload: String)

    fun setCategoryEnabled(type: Int, enabled: Boolean)
}

object BandHaptics {
    /** Phase 1: no BLE transport ported yet. Phase 4 swaps in the AAR-backed impl. */
    @Volatile
    var impl: BandHapticBridge = NoOpBandHapticBridge
}

object NoOpBandHapticBridge : BandHapticBridge {
    override fun push(type: Int, payload: String) {
        // Bytecode-level guard: any future implementation must keep this invariant.
        require(payload == HapticPayload.VALUE) { "haptic payload must be the constant" }
    }

    override fun setCategoryEnabled(type: Int, enabled: Boolean) = Unit
}

/**
 * Single funnel for every haptic. This is the ONLY call site of
 * [BandHapticBridge.push], so the payload argument is always the constant "h59";
 * no caller-supplied String can reach the band.
 */
object PushHaptics {
    fun buzz(type: Int) {
        if (!PushState.enabled) return
        val payload = HapticPayload.VALUE
        require(payload == HapticPayload.VALUE) { "haptic payload invariant violated" }
        BandHaptics.impl.push(type, payload)
    }
}

/**
 * Real vendor-backed haptics. Signatures confirmed with javap against the
 * bundled AAR: MessPushUtil.pushMsg(int, String), SetANCSReq.setX(boolean),
 * CommandHandle.executeReqCmd(BaseReqCmd, ICommandResponse).
 *
 * ONLY the constant [HapticPayload.VALUE] is ever passed to the transport —
 * notification text, SMS bodies, caller numbers and package names cannot
 * reach this method's String argument from [PushHaptics.buzz].
 */
class QrBandHapticBridge : BandHapticBridge {
    override fun push(type: Int, payload: String) {
        require(payload == HapticPayload.VALUE) { "haptic payload invariant violated" }
        MessPushUtil.pushMsg(type, HapticPayload.VALUE)
    }

    override fun setCategoryEnabled(type: Int, enabled: Boolean) {
        val req = SetANCSReq().apply {
            when (type) {
                PushTypes.CALL -> setCall(enabled)
                PushTypes.SMS -> setSms(enabled)
                PushTypes.QQ -> setQq(enabled)
                PushTypes.WECHAT -> setWechat(enabled)
                PushTypes.FACEBOOK -> setFacebook(enabled)
                PushTypes.WHATSAPP -> setWhatsapp(enabled)
                PushTypes.TWITTER -> setTwitter(enabled)
                PushTypes.SKYPE -> setSkype(enabled)
                PushTypes.LINE -> setLine(enabled)
                PushTypes.LINKEDIN -> setLinkedin(enabled)
                PushTypes.INSTAGRAM -> setInstagram(enabled)
                PushTypes.TIM -> setTim(enabled)
                PushTypes.SNAPCHAT -> setSnapchat(enabled)
                else -> setOther(enabled)
            }
        }
        CommandHandle.getInstance().executeReqCmd(req, object : ICommandResponse<BaseRspCmd> {
            override fun onDataResponse(rsp: BaseRspCmd) = Unit
        })
    }
}

// Legacy reference sketch kept for provenance:
// class QrBandHapticBridge(private val app: Context) : BandHapticBridge {
//     override fun push(type: Int, payload: String) {
//         require(payload == HapticPayload.VALUE) { "haptic payload invariant violated" }
//         MessPushUtil.pushMsg(type, HapticPayload.VALUE) // constant only, never event text
//     }
//     override fun setCategoryEnabled(type: Int, enabled: Boolean) {
//         val req = SetANCSReq().apply {
//             when (type) {
//                 PushTypes.CALL -> setCall(enabled)
//                 PushTypes.SMS -> setSms(enabled)
//                 PushTypes.QQ -> setQq(enabled)
//                 PushTypes.WECHAT -> setWechat(enabled)
//                 PushTypes.FACEBOOK -> setFacebook(enabled)
//                 PushTypes.WHATSAPP -> setWhatsapp(enabled)
//                 PushTypes.TWITTER -> setTwitter(enabled)
//                 PushTypes.SKYPE -> setSkype(enabled)
//                 PushTypes.LINE -> setLine(enabled)
//                 PushTypes.LINKEDIN -> setLinkedin(enabled)
//                 PushTypes.INSTAGRAM -> setInstagram(enabled)
//                 PushTypes.TIM -> setTim(enabled)
//                 PushTypes.SNAPCHAT -> setSnapchat(enabled)
//                 else -> setOther(enabled)
//             }
//         }
//         CommandHandle.getInstance().executeReqCmd(req, object : ICommandResponse<BaseRspCmd> {
//             override fun onDataResponse(rsp: BaseRspCmd) = Unit
//         })
//     }
// }
