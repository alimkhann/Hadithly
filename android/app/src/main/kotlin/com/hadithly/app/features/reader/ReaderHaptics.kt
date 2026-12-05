package com.hadithly.app.features.reader

import android.view.HapticFeedbackConstants
import android.view.View

enum class ReaderHapticKind {
    MENU_OPEN_CLOSE,
    MENU_ITEM,
    TAP_TOGGLE,
    LONG_PRESS_MENU,
    BOOKMARK_FAVORITE_ADD,
    REJECT_BOTH_HIDDEN,
}

object ReaderHaptics {
    fun constantFor(kind: ReaderHapticKind): Int = when (kind) {
        ReaderHapticKind.MENU_OPEN_CLOSE -> HapticFeedbackConstants.CLOCK_TICK
        ReaderHapticKind.MENU_ITEM -> HapticFeedbackConstants.CONTEXT_CLICK
        ReaderHapticKind.TAP_TOGGLE -> HapticFeedbackConstants.KEYBOARD_TAP
        ReaderHapticKind.LONG_PRESS_MENU -> HapticFeedbackConstants.CONTEXT_CLICK
        ReaderHapticKind.BOOKMARK_FAVORITE_ADD -> HapticFeedbackConstants.CONFIRM
        ReaderHapticKind.REJECT_BOTH_HIDDEN -> HapticFeedbackConstants.REJECT
    }

    fun perform(view: View, kind: ReaderHapticKind): Boolean =
        view.performHapticFeedback(constantFor(kind))
}
