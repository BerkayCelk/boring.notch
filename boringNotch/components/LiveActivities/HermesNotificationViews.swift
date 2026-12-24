//
//  HermesNotificationViews.swift
//  boringNotch
//
//  Hermes bridge notification UI. V2.
//
//  Referans → Al / Alma / Bitti kriteri
//  -------------------------------------
//  1) 60fps.design/shots/shazam-dynamic-island-listening (kapali pill)
//     Al   : kompakt pill — solda rozet, sagda canli mini gorsellestirici, ortada siyah centik boslugu.
//     Alma : Shazam logosu / surekli buyuk donusler.
//     Bitti: kapali centikte bildirim suresince rozet + 3 cubuklu dalga; giris 280ms ease-out, sonrasi sessiz.
//  2) 60fps.design/shots/apple-torch-interaction (acik kart)
//     Al   : acik overlay'in sivi hissi, tek yuzeyde icerik + kontrol.
//     Alma : iOS fener kontrolu / tonu.
//     Bitti: 132pt icinde rozet + baslik + govde + kapatma; giriste 0.96→1 scale + fade (280ms ease-out).
//
//  Motion: improve-animations/AUDIT.md — giris ease-out cubic-bezier(0.23,1,0.32,1) 280ms,
//  cikis 200ms, surekli donen gradyan/sparkle donguleri kaldirildi; reduce-motion desteklenir.
//

import Defaults
import SwiftUI

private let hermesPurple = Color(red: 0.56, green: 0.36, blue: 1.0)
private let hermesCyan = Color(red: 0.20, green: 0.80, blue: 1.0)

private let hermesEnter = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.28)
private let hermesExit = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)

private struct HermesBadge: View {
    let size: CGFloat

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
        }
        .frame(width: size, height: size)
        .shadow(color: hermesPurple.opacity(0.45), radius: size * 0.12)
    }
}

/// Shazam-style mini visualizer for the closed pill.
private struct HermesBars: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animating = false

    private let heights: [CGFloat] = [0.42, 0.72, 0.54]

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(hermesCyan)
                    .frame(width: 2.5, height: size * heights[index])
                    .scaleEffect(y: animating ? 1.0 : 0.45, anchor: .center)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 0.72)
                                .repeatForever(autoreverses: true)
                                .delay(Double(index) * 0.12),
                        value: animating
                    )
            }
        }
        .frame(width: size, height: size)
        .onAppear { animating = true }
        .onDisappear { animating = false }
    }
}

private struct HermesPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// Closed-notch pill shown while a Hermes notification is active.
struct HermesLiveActivity: View {
    @EnvironmentObject private var vm: BoringViewModel
    let notification: HermesNotification

    @State private var appeared = false

    private var itemSize: CGFloat {
        max(0, vm.effectiveClosedNotchHeight - 12)
    }

    var body: some View {
        HStack(spacing: 0) {
            HermesBadge(size: itemSize)
                .scaleEffect(appeared ? 1 : 0.7)
                .opacity(appeared ? 1 : 0)

            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width - cornerRadiusInsets.closed.top)

            HermesBars(size: itemSize)
                .opacity(appeared ? 1 : 0)
        }
        .frame(height: vm.effectiveClosedNotchHeight)
        .onAppear {
            withAnimation(hermesEnter) { appeared = true }
        }
    }
}

/// Open-notch card for a Hermes notification.
struct HermesExpandedView: View {
    @ObservedObject private var manager = HermesNotifyManager.shared
    let notification: HermesNotification

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(alignment: .center, spacing: 12) {
                HermesBadge(size: 40)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Hermes")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .tracking(1.6)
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

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                hermesPurple.opacity(0.16),
                                Color.black.opacity(0.01),
                                hermesCyan.opacity(0.12),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                hermesPurple.opacity(0.55),
                                hermesCyan.opacity(0.2),
                                Color.white.opacity(0.06),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )

            Button {
                withAnimation(hermesExit) {
                    manager.dismissActive(token: notification.id)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(HermesPressStyle())
            .padding(6)
        }
        .scaleEffect(appeared ? 1 : 0.96, anchor: .top)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.01) : hermesEnter) { appeared = true }
            manager.holdActive()
        }
        .onDisappear {
            manager.resumeDismiss()
        }
    }
}
