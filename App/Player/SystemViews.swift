import AVKit
import MediaPlayer
import SwiftUI

/// Changes the volume of the device. Empty in the simulator.
struct VolumeSlider: UIViewRepresentable {
    private final class VolumeView: MPVolumeView {
        override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect { bounds }

        /// Hides the built-in AirPlay button, because the player has its own.
        override func layoutSubviews() {
            super.layoutSubviews()
            for case let button as UIButton in subviews { button.isHidden = true }
        }
    }

    func makeUIView(context: Context) -> MPVolumeView {
        let view = VolumeView()
        view.setVolumeThumbImage(UIImage(), for: .normal)
        view.setMinimumVolumeSliderImage(bar(opacity: 0.65), for: .normal)
        view.setMaximumVolumeSliderImage(bar(opacity: 0.25), for: .normal)
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}

    private func bar(opacity: Double) -> UIImage {
        let height = PositionSlider.barHeight
        let size = CGSize(width: height + 1, height: height)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(white: 1, alpha: opacity).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: height / 2).fill()
        }
        .resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: height / 2, bottom: 0, right: height / 2))
    }
}

/// Opens the system's list of AirPlay and Bluetooth devices.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(white: 1, alpha: 0.6)
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
