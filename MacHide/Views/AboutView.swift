import SwiftUI
import AppKit

struct AboutView: View {
    var body: some View {
        VStack(spacing: 18) {
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(radius: 8)
            } else {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.cyan)
            }

            VStack(spacing: 4) {
                Text("MacPulse")
                    .font(.title.weight(.bold))
                Text("Version 2.0.0 (macOS 13.0+)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("macOS System Health, Uninstaller, Cleaner & Visibility Suite")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(spacing: 10) {
                Text("Developed by")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("Khalequzzaman")
                    .font(.headline.weight(.semibold))

                HStack(spacing: 16) {
                    if let portfolioURL = URL(string: "https://sysninja.net/") {
                        Link(destination: portfolioURL) {
                            Label("sysninja.net", systemImage: "globe")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let emailURL = URL(string: "mailto:hello@sysninja.net") {
                        Link(destination: emailURL) {
                            Label("hello@sysninja.net", systemImage: "envelope.fill")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            Divider()

            Text("Copyright © 2026 Khalequzzaman. Released under the MIT License.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(width: 420)
        .preferredColorScheme(.dark)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
