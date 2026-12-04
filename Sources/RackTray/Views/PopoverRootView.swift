import SwiftUI

public struct PopoverRootView: View {
    @Bindable var viewModel: HUDViewModel

    public init(viewModel: HUDViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 10) {
            topBar

            if viewModel.activeTab == .dashboard {
                ScrollView {
                    VStack(spacing: 10) {
                        ProxmoxSectionView(viewModel: viewModel)
                        RipperSectionView(viewModel: viewModel)
                        OffloadSectionView(viewModel: viewModel)
                    }
                    .padding(.bottom, 4)
                }
            } else {
                SettingsView(viewModel: viewModel)
            }
        }
        .padding(12)
        .frame(width: 396)
        .frame(minHeight: 340, maxHeight: 620)
        .background(popoverBackground)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.orange.opacity(0.9), .indigo.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)
                Image(systemName: "server.rack")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("RackTray")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Text(viewModel.activeTab == .dashboard ? "Homelab & Media Ripper HUD" : "Preferences & Credentials")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if viewModel.activeTab == .dashboard {
                Button {
                    Task { await viewModel.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Refresh Now")
            }

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    viewModel.settingsBannerMessage = nil
                    viewModel.activeTab = (viewModel.activeTab == .dashboard) ? .settings : .dashboard
                }
            } label: {
                Image(systemName: viewModel.activeTab == .dashboard ? "gearshape.fill" : "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(viewModel.activeTab == .dashboard ? "Open Settings" : "Back to HUD")
        }
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private var popoverBackground: some View {
        if #available(macOS 26.0, *) {
            Color.clear
                .background(.ultraThinMaterial)
        } else {
            Rectangle()
                .fill(.regularMaterial)
        }
    }
}
