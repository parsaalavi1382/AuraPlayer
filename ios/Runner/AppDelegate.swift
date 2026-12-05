import AVFoundation
import AVKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var audioChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let ch = FlutterMethodChannel(
      name: "com.auraplayer/audio_output",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    audioChannel = ch

    ch.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getOutputDevices":
        result(self?.getOutputDevices() ?? [])
      case "setOutputDevice":
        let args = call.arguments as? [String: Any]
        let name = args?["name"] as? String ?? "auto"
        result(self?.setOutputDevice(name) ?? false)
      case "openSystemOutputSwitcher":
        result(self?.openSystemOutputSwitcher() ?? false)
      default:
        result(FlutterMethodNotImplemented)
        private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
      private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleRouteChange),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )
    private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}

  @objc private func handleRouteChange(_ notification: Notification) {
    audioChannel?.invokeMethod("onDevicesChanged", arguments: nil)
    private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}

  private func getOutputDevices() -> [[String: String]] {
    let session = AVAudioSession.sharedInstance()
    var out: [[String: String]] = [
      ["name": "ios_speaker", "description": "Phone Speaker"]
    ]
    var seen = Set<String>(["Phone Speaker"])

    for port in session.currentRoute.outputs {
      let label: String
      switch port.portType {
      case .builtInSpeaker:
        label = "Phone Speaker"
      case .builtInReceiver:
        label = "Phone Receiver"
      case .headphones, .headsetMic:
        label = "Wired Headphones"
      case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .airPlay:
        label = port.portName.isEmpty ? "Bluetooth / AirPlay" : port.portName
      default:
        label = port.portName
        private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
      if !label.isEmpty && !seen.contains(label) {
        seen.insert(label)
        out.append(["name": "ios_\(port.uid)", "description": label])
        private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
      private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
    return out
    private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}

  private func setOutputDevice(_ name: String) -> Bool {
    let session = AVAudioSession.sharedInstance()
    do {
      if name == "ios_speaker" {
        try session.overrideOutputAudioPort(.speaker)
        private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
} else {
        try session.overrideOutputAudioPort(.none)
        private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
      return true
      private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
} catch {
      return false
      private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
    private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
  private func openSystemOutputSwitcher() -> Bool {
    DispatchQueue.main.async {
      let picker = AVRoutePickerView(frame: .zero)
      for subview in picker.subviews {
        if let button = subview as? UIButton {
          button.sendActions(for: .touchUpInside)
          break
        }
      }
    }
    return true
  }
}
