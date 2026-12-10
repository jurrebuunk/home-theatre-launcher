import QtQuick
import QtQuick.Effects

// A soft shadow under a floating surface (sheets, dialogs, notifications,
// the volume pill)
// so its edge shows over a menu sheet of the same colour. Use as
// `layer.effect: DropShadow {}` with `layer.enabled` only with the GPU renderer.
MultiEffect {
    shadowEnabled: true
    shadowColor: "#000000"
    shadowOpacity: 0.55
    shadowBlur: 0.8
    blurMax: 40
    shadowVerticalOffset: Theme.px(8)
    shadowHorizontalOffset: 0
    autoPaddingEnabled: true
}
