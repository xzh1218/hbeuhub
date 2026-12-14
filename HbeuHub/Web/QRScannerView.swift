import SwiftUI
import AVFoundation
import AudioToolbox

/// 全屏扫码。洗衣机的设备码、寝室楼下的二维码都能扫。
/// 关不关由外部的 scanRequest 绑定决定，这里不自己 dismiss。
struct QRScannerView: View {
    let tint: Color
    let onResult: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        ScannerRepresentable(tint: UIColor(tint), onResult: onResult, onCancel: onCancel)
            .ignoresSafeArea()
    }
}

struct ScannerRepresentable: UIViewControllerRepresentable {
    let tint: UIColor
    let onResult: (String) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.tintColor = tint
        controller.onResult = onResult
        controller.onCancel = onCancel
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

final class ScannerViewController: UIViewController {
    var onResult: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var tintColor: UIColor = .systemBlue

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.hbeuhub.scanner.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasReported = false
    private var torchOn = false

    private let hintLabel = UILabel()
    private let torchButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let dimView = UIView()
    private let scanLine = UIView()
    private let frameLayer = CAShapeLayer()

    /// 取景框，居中，边长取屏宽的 72% 与 300pt 中的小值。
    private var scanRect: CGRect {
        let side = min(300, view.bounds.width * 0.72)
        return CGRect(
            x: view.bounds.midX - side / 2,
            y: view.bounds.midY - side / 2 - 30,
            width: side,
            height: side
        )
    }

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
        layoutOverlay()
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

    // MARK: - 界面搭建

    private func buildOverlay() {
        // 半透明遮罩，中间挖出取景框
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.52)
        dimView.isUserInteractionEnabled = false
        view.addSubview(dimView)

        // 取景框四角
        frameLayer.strokeColor = UIColor.white.cgColor
        frameLayer.fillColor = UIColor.clear.cgColor
        frameLayer.lineWidth = 4
        frameLayer.lineCap = .round
        frameLayer.lineJoin = .round
        view.layer.addSublayer(frameLayer)

        // 扫描线
        scanLine.backgroundColor = tintColor
        scanLine.layer.cornerRadius = 1
        scanLine.layer.shadowColor = tintColor.cgColor
        scanLine.layer.shadowOpacity = 0.9
        scanLine.layer.shadowRadius = 6
        scanLine.layer.shadowOffset = .zero
        scanLine.isUserInteractionEnabled = false
        view.addSubview(scanLine)

        // 提示
        hintLabel.text = "对准二维码，扫到自动识别"
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        hintLabel.font = .preferredFont(forTextStyle: .subheadline)
        hintLabel.adjustsFontForContentSizeCategory = true
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        view.addSubview(hintLabel)

        // 关闭
        var closeConfig = UIButton.Configuration.gray()
        closeConfig.image = UIImage(systemName: "xmark")
        closeConfig.baseForegroundColor = .white
        closeConfig.cornerStyle = .capsule
        closeButton.configuration = closeConfig
        closeButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        closeButton.accessibilityLabel = "关闭扫码"
        view.addSubview(closeButton)

        // 手电筒
        var torchConfig = UIButton.Configuration.gray()
        torchConfig.image = UIImage(systemName: "flashlight.off.fill")
        torchConfig.baseForegroundColor = .white
        torchConfig.cornerStyle = .capsule
        torchButton.configuration = torchConfig
        torchButton.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)
        torchButton.accessibilityLabel = "补光"
        torchButton.isHidden = true
        view.addSubview(torchButton)
    }

    private func layoutOverlay() {
        let rect = scanRect
        dimView.frame = view.bounds

        let hole = UIBezierPath(rect: view.bounds)
        hole.append(UIBezierPath(roundedRect: rect, cornerRadius: 26))
        let mask = CAShapeLayer()
        mask.path = hole.cgPath
        mask.fillRule = .evenOdd
        dimView.layer.mask = mask

        frameLayer.path = cornerPath(in: rect, length: 34).cgPath
        frameLayer.frame = view.bounds

        scanLine.frame = CGRect(x: rect.minX + 14, y: rect.minY + 6,
                                width: rect.width - 28, height: 2)
        startScanAnimation(in: rect)

        let buttonSize: CGFloat = 44
        let topInset = view.safeAreaInsets.top + 12
        closeButton.frame = CGRect(x: 20, y: topInset, width: buttonSize, height: buttonSize)
        torchButton.frame = CGRect(x: view.bounds.width - 20 - buttonSize, y: topInset,
                                   width: buttonSize, height: buttonSize)

        hintLabel.frame = CGRect(x: 32, y: rect.maxY + 28,
                                 width: view.bounds.width - 64, height: 0)
        hintLabel.sizeToFit()
        hintLabel.frame.origin.x = (view.bounds.width - hintLabel.frame.width) / 2
    }

    /// 四个角各画一段 L 形折线。直角比圆弧更接近相机取景框的视觉。
    private func cornerPath(in rect: CGRect, length: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        let l = length
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))

        path.move(to: CGPoint(x: rect.maxX - l, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))

        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - l))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - l, y: rect.maxY))

        path.move(to: CGPoint(x: rect.minX + l, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        return path
    }

    private func startScanAnimation(in rect: CGRect) {
        scanLine.layer.removeAnimation(forKey: "scan")
        let travel = rect.height - 12
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = 0
        animation.toValue = travel
        animation.duration = 2.4
        animation.repeatCount = .infinity
        animation.autoreverses = true
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        scanLine.layer.add(animation, forKey: "scan")
    }

    private func showPermissionDenied() {
        hintLabel.text = "没有相机权限。去「设置 → 菜菜」打开相机再扫。"
        scanLine.isHidden = true
    }

    private func showUnavailable() {
        hintLabel.text = "这台设备打不开相机"
        scanLine.isHidden = true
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
