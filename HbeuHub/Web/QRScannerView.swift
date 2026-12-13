import SwiftUI
import AVFoundation
import AudioToolbox

/// 全屏扫码。洗衣机的设备码、寝室楼下的二维码都能扫。
/// 关不关由外部的 scanRequest 绑定决定，这里不自己 dismiss。
struct QRScannerView: View {
    let onResult: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        ScannerRepresentable(onResult: onResult, onCancel: onCancel)
            .ignoresSafeArea()
    }
}

struct ScannerRepresentable: UIViewControllerRepresentable {
    let onResult: (String) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onResult = onResult
        controller.onCancel = onCancel
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

final class ScannerViewController: UIViewController {
    var onResult: ((String) -> Void)?
    var onCancel: (() -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.hbeuhub.scanner.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasReported = false
    private var torchOn = false

    private let hintLabel = UILabel()
    private let torchButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildOverlay()
        prepareSession()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startRunning()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopRunning()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    // MARK: - 采集

    private func prepareSession() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureInputs()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureInputs()
                        self?.startRunning()
                    } else {
                        self?.showPermissionDenied()
                    }
                }
            }
        default:
            showPermissionDenied()
        }
    }

    private func configureInputs() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            showUnavailable()
            return
        }
        session.beginConfiguration()
        if session.canAddInput(input) { session.addInput(input) }

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr, .ean13, .code128, .code39]
        }
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.insertSublayer(preview, at: 0)
        previewLayer = preview

        torchButton.isHidden = !(device.hasTorch && device.isTorchAvailable)
    }

    private func startRunning() {
        guard !session.isRunning, !session.inputs.isEmpty else { return }
        sessionQueue.async { [weak self] in
            self?.session.startRunning()
        }
    }

    private func stopRunning() {
        guard session.isRunning else { return }
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    // MARK: - 界面

    private func buildOverlay() {
        let cutout = UIView()
        cutout.translatesAutoresizingMaskIntoConstraints = false
        cutout.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        cutout.layer.borderWidth = 2
        cutout.layer.cornerRadius = 20
        view.addSubview(cutout)

        hintLabel.text = "对准二维码"
        hintLabel.textColor = .white
        hintLabel.font = .systemFont(ofSize: 15, weight: .medium)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hintLabel)

        var closeConfig = UIButton.Configuration.gray()
        closeConfig.image = UIImage(systemName: "xmark")
        closeConfig.baseForegroundColor = .white
        closeConfig.cornerStyle = .capsule
        let close = UIButton(configuration: closeConfig)
        close.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(close)

        var torchConfig = UIButton.Configuration.gray()
        torchConfig.image = UIImage(systemName: "flashlight.off.fill")
        torchConfig.baseForegroundColor = .white
        torchConfig.cornerStyle = .capsule
        torchButton.configuration = torchConfig
        torchButton.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)
        torchButton.translatesAutoresizingMaskIntoConstraints = false
        torchButton.isHidden = true
        view.addSubview(torchButton)

        NSLayoutConstraint.activate([
            cutout.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cutout.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            cutout.widthAnchor.constraint(equalToConstant: 240),
            cutout.heightAnchor.constraint(equalToConstant: 240),

            hintLabel.topAnchor.constraint(equalTo: cutout.bottomAnchor, constant: 24),
            hintLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),

            close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            close.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            close.widthAnchor.constraint(equalToConstant: 40),
            close.heightAnchor.constraint(equalToConstant: 40),

            torchButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            torchButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            torchButton.widthAnchor.constraint(equalToConstant: 40),
            torchButton.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    private func showPermissionDenied() {
        hintLabel.text = "没有相机权限。去「设置 → 湖工小站」打开相机再扫。"
    }

    private func showUnavailable() {
        hintLabel.text = "这台设备打不开相机"
    }

    // MARK: - 动作

    @objc private func handleCancel() {
        stopRunning()
        onCancel?()
    }

    @objc private func toggleTorch() {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        guard (try? device.lockForConfiguration()) != nil else { return }
        torchOn.toggle()
        device.torchMode = torchOn ? .on : .off
        device.unlockForConfiguration()

        var config = torchButton.configuration
        config?.image = UIImage(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
        torchButton.configuration = config
    }
}

extension ScannerViewController: AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !hasReported,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue, !value.isEmpty else { return }

        hasReported = true
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        stopRunning()
        if torchOn { toggleTorch() }
        onResult?(value)
    }
}
