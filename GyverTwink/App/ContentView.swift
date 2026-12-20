import SwiftUI

private enum TwinkPalette {
    static let background = Color(red: 0.035, green: 0.043, blue: 0.065)
    static let panel = Color(red: 0.085, green: 0.098, blue: 0.13)
    static let accent = Color(red: 0.40, green: 0.52, blue: 1.0)
    static let muted = Color.white.opacity(0.56)
}

struct ContentView: View {
    @EnvironmentObject private var controller: GyverTwinkController
    @State private var brightness = 100.0
    @State private var ledCount = 50.0
    @State private var effectScale = 50.0
    @State private var effectSpeed = 150.0
    @State private var showAllEffects = false
    @State private var showManualConnection = false
    @State private var manualIP = ""
    @State private var showCalibration = false
    @State private var showRename = false
    @State private var renameName = ""

    private let effects = [
        "Party", "Rainbow", "Stripe", "Sunset", "Pepsi",
        "Warm", "Cold", "Hot", "Pink", "Cyber",
        "Red / White", "Party Noise", "Rainbow Noise", "Stripe Noise",
        "Sunset Noise", "Pepsi Noise", "Warm Noise", "Cold Noise",
        "Hot Noise", "Pink Noise", "Cyber Noise", "Red / White Noise"
    ]
    private let effectColors: [[Color]] = [
        [.pink, .purple, .blue], [.red, .orange, .yellow, .green, .blue], [.cyan, .blue, .purple],
        [.orange, .pink, .purple], [.blue, .red], [.yellow, .orange, .red], [.cyan, .blue],
        [.red, .orange, .yellow], [.pink, .purple], [.blue, .purple, .pink], [.red, .white]
    ]

    private var device: TwinkDevice? { controller.selectedDevice }
    private var settings: TwinkSettings? { device?.settings }

    var body: some View {
        ZStack {
            TwinkPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    deviceCard
                    if device != nil {
                        powerCard
                        effectsSection
                        controlsCard
                        automationCard
                    } else {
                        emptyState
                    }
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 36)
            }
        }
        .onChange(of: settings?.brightness) { value in if let value { brightness = Double(value) } }
        .onChange(of: settings?.ledCount) { value in if let value { ledCount = Double(value) } }
        .onChange(of: device?.effectSettings.scale) { value in if let value { effectScale = Double(value) } }
        .onChange(of: device?.effectSettings.speed) { value in if let value { effectSpeed = Double(value) } }
        .sheet(isPresented: $showManualConnection) {
            NavigationStack {
                Form {
                    Section("Controller IP") {
                        TextField("192.168.1.50", text: $manualIP)
                            .keyboardType(.decimalPad)
                            .textInputAutocapitalization(.never)
                    }
                    Section {
                        Button("Connect") {
                            controller.addManualDevice(ip: manualIP)
                            showManualConnection = false
                        }
                    }
                }
                .navigationTitle("Add GyverTwink")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showManualConnection = false } } }
            }
        }
        .sheet(isPresented: $showCalibration) {
            if let selectedIP = controller.selectedDeviceID {
                CameraCalibrationView(deviceIP: selectedIP, controller: controller)
            }
        }
        .sheet(isPresented: $showRename) {
            NavigationStack {
                Form {
                    TextField("Device name", text: $renameName)
                    Button("Save") {
                        if let id = controller.selectedDeviceID {
                            controller.renameDevice(id, name: renameName)
                        }
                        showRename = false
                    }
                }
                .navigationTitle("Rename Device")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showRename = false } } }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("GYVERTWINK").font(.system(size: 12, weight: .bold, design: .rounded)).tracking(3).foregroundStyle(TwinkPalette.accent)
                Text("Lighting, reimagined.").font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
            Spacer()
            Button { controller.discover() } label: {
                Image(systemName: controller.isSearching ? "ellipsis" : "arrow.clockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 15))
            }
            .disabled(controller.isSearching)
            Button { showManualConnection = true } label: {
                Image(systemName: "plus")
                    .frame(width: 46, height: 46)
                    .background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 15))
            }
        }
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("CONTROLLER", systemImage: "cpu")
                    .font(.system(size: 11, weight: .bold)).tracking(1.4).foregroundStyle(TwinkPalette.muted)
                Spacer()
                Circle().fill(device?.settings == nil ? Color.orange : Color.green).frame(width: 7, height: 7)
                Text(device?.settings == nil ? "Searching / offline" : "Connected")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(TwinkPalette.muted)
            }
            if controller.devices.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No lights found").font(.system(size: 18, weight: .semibold))
                        Text("Make sure your controller is on the same Wi-Fi network.").font(.system(size: 12)).foregroundStyle(TwinkPalette.muted)
                    }
                    Spacer()
                    Button("Scan") { controller.discover() }
                        .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 15).padding(.vertical, 10)
                        .background(TwinkPalette.accent, in: Capsule())
                }
            } else {
                Menu {
                    ForEach(controller.devices) { item in
                        Button {
                            controller.selectDevice(item.id)
                        } label: {
                            Label("\(item.name) · \(item.ip)", systemImage: item.id == controller.selectedDeviceID ? "checkmark.circle.fill" : "lightbulb")
                        }
                        .contextMenu {
                            Button("Rename") {
                                controller.selectDevice(item.id)
                                renameName = item.name
                                showRename = true
                            }
                            Button("Remove", role: .destructive) { controller.removeDevice(item.id) }
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "wifi").foregroundStyle(TwinkPalette.accent)
                        Text(device?.name ?? "Select controller").font(.system(size: 18, weight: .semibold, design: .rounded))
                        Spacer()
                        Text("CHANGE").font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(TwinkPalette.muted)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(TwinkPalette.muted)
                    }
                    .foregroundStyle(.white)
                }
                HStack(spacing: 16) {
                    metric("LEDs", value: "\(settings?.ledCount ?? 0)")
                    metric("Brightness", value: "\(settings?.brightness ?? 0)%")
                    metric("Protocol", value: "Legacy UDP")
                }
                if device != nil {
                    Button {
                        showCalibration = true
                    } label: {
                        Label("Camera Calibration", systemImage: "camera.viewfinder")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(TwinkPalette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .foregroundStyle(TwinkPalette.accent)
                }
            }
            Text(controller.status).font(.system(size: 11)).foregroundStyle(TwinkPalette.muted)
            Text(controller.networkStatus).font(.system(size: 10)).foregroundStyle(TwinkPalette.muted)
            if let error = controller.lastError {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange)
            }
        }
        .padding(17)
        .background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(TwinkPalette.muted)
            Text(value).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white)
        }
    }

    private var powerCard: some View {
        HStack(spacing: 15) {
            ZStack {
                Circle().fill(Color.white.opacity(0.07)).frame(width: 48, height: 48)
                Image(systemName: "lightbulb.fill").font(.system(size: 20)).foregroundStyle(settings?.isOn == true ? Color.yellow : TwinkPalette.muted)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(settings?.isOn == true ? "Lights are on" : "Lights are off").font(.system(size: 17, weight: .semibold))
                Text("Power control").font(.system(size: 12)).foregroundStyle(TwinkPalette.muted)
            }
            Spacer()
            Toggle("Power", isOn: Binding(get: { settings?.isOn ?? false }, set: { controller.setPower($0) }))
                .labelsHidden().tint(TwinkPalette.accent)
        }
        .padding(16).background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 20))
    }

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionHeader("Effects", subtitle: "22 original modes")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Array(effects.enumerated()), id: \.offset) { index, name in
                    effectTile(index: index, name: name)
                }
            }
        }
    }

    private func effectTile(index: Int, name: String) -> some View {
        let selected = device?.selectedEffect == index
        let favorite = device?.favoriteEffects.contains(index) == true
        let palette = effectColors[index % effectColors.count]
        return VStack(spacing: 0) {
            Button {
                controller.selectEffect(index)
            } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(Array(palette.enumerated()), id: \.offset) { _, color in
                        Rectangle().fill(color).frame(height: 5)
                    }
                }
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(index < 11 ? "GRADIENT" : "NOISE").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(TwinkPalette.muted)
                    }
                    Spacer(minLength: 2)
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(TwinkPalette.accent) }
                }
            }
            .padding(12)
            .background(selected ? TwinkPalette.accent.opacity(0.17) : TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(selected ? TwinkPalette.accent.opacity(0.8) : Color.white.opacity(0.04), lineWidth: 1))
            }
            .buttonStyle(.plain)
            Button {
                controller.toggleFavoriteEffect(index)
            } label: {
                Label(favorite ? "Favorite" : "Add favorite", systemImage: favorite ? "star.fill" : "star")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(favorite ? .yellow : TwinkPalette.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader("Fine tune", subtitle: "Adjust the selected effect")
            sliderRow(title: "Brightness", value: $brightness, range: 0...255, valueText: "\(Int(brightness))") {
                controller.setBrightness(Int(brightness))
            }
            sliderRow(title: "Effect scale", value: $effectScale, range: 0...255, valueText: "\(Int(effectScale))") {
                controller.setEffectScale(Int(effectScale))
            }
            sliderRow(title: "Effect speed", value: $effectSpeed, range: 0...255, valueText: "\(Int(effectSpeed))") {
                controller.setEffectSpeed(Int(effectSpeed))
            }
            Divider().overlay(Color.white.opacity(0.08))
            sliderRow(title: "LED count", value: $ledCount, range: 1...500, valueText: "\(Int(ledCount))") {
                controller.setLEDCount(Int(ledCount))
            }
            Text("Changing LED count updates the controller's stored configuration.")
                .font(.system(size: 10)).foregroundStyle(TwinkPalette.muted)
        }
        .padding(17).background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, valueText: String, onCommit: @escaping () -> Void) -> some View {
        VStack(spacing: 7) {
            HStack {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                Spacer()
                Text(valueText).font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(TwinkPalette.accent)
            }
            Slider(value: value, in: range, onEditingChanged: { editing in if !editing { onCommit() } })
                .tint(TwinkPalette.accent)
        }
    }

    private var automationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Automation", subtitle: "Original firmware features")
            toggleRow("Auto change effects", isOn: settings?.autoChange ?? false) { controller.setAutoChange($0) }
            toggleRow("Random effect order", isOn: settings?.randomChange ?? false) { controller.setRandomChange($0) }
            HStack {
                Text("Change interval").font(.system(size: 13, weight: .medium))
                Spacer()
                Text("\(settings?.changePeriod ?? 1) min").font(.system(size: 12, weight: .semibold)).foregroundStyle(TwinkPalette.accent)
            }
            Slider(value: Binding(get: { Double(settings?.changePeriod ?? 1) }, set: { controller.setChangePeriod(Int($0)) }), in: 1...10, step: 1).tint(TwinkPalette.accent)
            Divider().overlay(Color.white.opacity(0.08))
            toggleRow("Sleep timer", isOn: settings?.timerEnabled ?? false) { controller.setTimerEnabled($0) }
            HStack {
                Text("Turn off after").font(.system(size: 13, weight: .medium))
                Spacer()
                Text("\(settings?.timerMinutes ?? 60) min").font(.system(size: 12, weight: .semibold)).foregroundStyle(TwinkPalette.accent)
            }
            Slider(value: Binding(get: { Double(settings?.timerMinutes ?? 60) }, set: { controller.setTimerMinutes(Int($0)) }), in: 1...240, step: 1).tint(TwinkPalette.accent)
        }
        .padding(17).background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func toggleRow(_ title: String, isOn: Bool, action: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer()
            Toggle(title, isOn: Binding(get: { isOn }, set: action)).labelsHidden().tint(TwinkPalette.accent)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 32)).foregroundStyle(TwinkPalette.accent)
            Text("Your lights will appear here").font(.system(size: 17, weight: .semibold))
            Text("Connect your iPhone to the same Wi-Fi network as GyverTwink, then scan.")
                .font(.system(size: 12)).foregroundStyle(TwinkPalette.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 35).padding(.horizontal, 20)
        .background(TwinkPalette.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private var footer: some View {
        HStack {
            Text("GYVERTWINK NEXT").tracking(2)
            Spacer()
            Text("LEGACY PROTOCOL · UDP 8888")
        }
        .font(.system(size: 9, weight: .bold)).foregroundStyle(TwinkPalette.muted)
    }

    private func sectionHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text(subtitle).font(.system(size: 11)).foregroundStyle(TwinkPalette.muted)
        }
    }
}
