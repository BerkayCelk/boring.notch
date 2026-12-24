//
//  HermesNotificationViews.swift
//  boringNotch
//
//  Flashy live activity + expanded card for notifications pushed through the
//  Hermes bridge.
//

import Defaults
import SwiftUI

private let hermesPurple = Color(red: 0.56, green: 0.36, blue: 1.0)
private let hermesCyan = Color(red: 0.20, green: 0.80, blue: 1.0)
private let hermesMint = Color(red: 0.35, green: 1.0, blue: 0.80)

private struct HermesBadge: View {
    let size: CGFloat
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [hermesPurple, hermesCyan],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "sparkles")
                .font(.system(size: size * 0.52, weight: .bold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(pulse ? 10 : -10))
        }
        .frame(width: size, height: size)
        .shadow(color: hermesPurple.opacity(pulse ? 0.95 : 0.4), radius: pulse ? size * 0.22 : size * 0.06)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

private struct SparkleBurst: View {
    @State private var burst = false

    var body: some View {
        ZStack {
            ForEach(0..<6, id: \.self) { index in
                let radians = Double(index) * 60.0 * .pi / 180.0
                Image(systemName: "sparkle")
                    .font(.system(size: index.isMultiple(of: 2) ? 8 : 5, weight: .bold))
                    .foregroundStyle(hermesCyan.opacity(burst ? 0.0 : 0.9))
                    .offset(
                        x: CGFloat(cos(radians)) * (burst ? 30 : 16),
                        y: CGFloat(sin(radians)) * (burst ? 30 : 16)
                    )
                    .scaleEffect(burst ? 0.3 : 1.0)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                burst = true
            }
        }
    }
}

/// Closed-notch pill shown while a Hermes notification is active.
struct HermesLiveActivity: View {
    @EnvironmentObject private var vm: BoringViewModel
    let notification: HermesNotification

    @State private var orbit = false

    private var itemSize: CGFloat {
        max(0, vm.effectiveClosedNotchHeight - 12)
    }

    var body: some View {
        HStack {
            HermesBadge(size: itemSize)

            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top)

            ZStack {
                Circle()
                    .stroke(
                        AngularGradient(
                            colors: [hermesPurple, hermesCyan, hermesMint, hermesPurple],
                            center: .center
                        ),
                        lineWidth: 1.5
                    )
                    .rotationEffect(.degrees(orbit ? 360 : 0))
                    .scaleEffect(orbit ? 1.12 : 0.9)
                    .opacity(orbit ? 0.9 : 0.45)
                Image(systemName: "sparkle")
                    .font(.system(size: itemSize * 0.36, weight: .bold))
                    .foregroundStyle(hermesCyan)
            }
            .frame(width: itemSize, height: itemSize)
        }
        .frame(height: vm.effectiveClosedNotchHeight)
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) {
                orbit = true
            }
        }
    }
}

/// Open-notch card for a Hermes notification.
struct HermesExpandedView: View {
    @ObservedObject private var manager = HermesNotifyManager.shared
    let notification: HermesNotification

    @State private var glow = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    SparkleBurst()
                    HermesBadge(size: 46)
                }
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("HERMES")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .tracking(2.2)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [hermesCyan, hermesPurple],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        Text(notification.receivedAt, style: .relative)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                    }

                    Text(notification.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let subtitle = notification.subtitle {
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if let body = notification.body {
                        Text(body)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary.opacity(0.9))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 300, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                hermesPurple.opacity(0.20),
                                Color.black.opacity(0.01),
                                hermesCyan.opacity(0.16),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let seconds = context.date.timeIntervalSinceReferenceDate
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            AngularGradient(
                                gradient: Gradient(colors: [hermesPurple, hermesCyan, hermesMint, hermesPurple]),
                                center: .center,
                                angle: .degrees(seconds * 70)
                            ),
                            lineWidth: 1.5
                        )
                }
            )
            .shadow(color: hermesPurple.opacity(glow ? 0.45 : 0.15), radius: glow ? 14 : 6)

            Button {
                manager.dismissActive(token: notification.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(6)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                glow = true
            }
            manager.holdActive()
        }
        .onDisappear {
            manager.resumeDismiss()
        }
    }
}
