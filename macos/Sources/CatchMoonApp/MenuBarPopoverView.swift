import CatchMoonCore
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var controller: DesktopController
    let onDismiss: () -> Void

    private var snap: DesktopSnapshot { controller.snapshot }
    private var palette: CatchMoonPalette { CatchMoonTheme.palette(dark: snap.dark) }

    private var timerSubtitle: String {
        let detail = snap.timerLabel.isEmpty ? snap.timerSubjectName : snap.timerLabel
        if detail.isEmpty {
            return snap.timerModeTitle
        }
        return "\(snap.timerModeTitle) · \(detail)"
    }

    private var timerModeSymbol: String {
        switch snap.timerMode {
        case 1: return "cup.and.saucer.fill"
        case 2: return "moon.zzz.fill"
        default: return "flame.fill"
        }
    }

    private var primaryTimerButtonLabel: String {
        if snap.timerRunning {
            return "暂停专注"
        } else if snap.timerActive {
            return "继续专注"
        } else {
            return "开始专注"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            topHeader
            pomodoroCard
            todaySummaryCard
            quickActionsGrid
            footerBar
        }
        .padding(14)
        .frame(width: 312)
        .background(palette.bg)
        .preferredColorScheme(snap.dark ? .dark : .light)
    }

    // MARK: - Sections

    private var examBadgeText: String {
        if snap.daysUntilExam > 0 {
            return "距 \(snap.examYear) 考研 \(snap.daysUntilExam) 天"
        } else if snap.daysUntilExam == 0 {
            return "\(snap.examYear) 今日开考"
        } else {
            return "\(snap.examYear) 考研已结束"
        }
    }

    private var topHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.brand)

            Text("CatchMoon的自习室")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.text)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(examBadgeText)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(palette.brand)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(palette.soft, in: Capsule())
        }
    }

    private var pomodoroCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(palette.line, lineWidth: 5)

                    Circle()
                        .trim(from: 0, to: min(max(snap.timerProgress, 0), 1))
                        .stroke(
                            palette.solid,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.35), value: snap.timerProgress)

                    Image(systemName: timerModeSymbol)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(snap.timerRunning ? palette.solid : palette.pencil)
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(snap.formattedClock)
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(palette.text)

                        if snap.timerRunning {
                            Circle()
                                .fill(palette.solid)
                                .frame(width: 7, height: 7)
                        } else if snap.timerActive {
                            Text("已暂停")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.brand)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.soft, in: Capsule())
                        }
                    }

                    Text(timerSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.sub)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button {
                    controller.toggleTimer()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: snap.timerRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text(primaryTimerButtonLabel)
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7.5)
                    .background(palette.solid, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    controller.resetTimer()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.brand)
                        .frame(width: 34, height: 32)
                        .background(palette.soft, in: Circle())
                }
                .buttonStyle(.plain)
                .help("重置计时")
            }
        }
        .padding(12)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.line, lineWidth: 1)
        )
    }

    private var todaySummaryCard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                metricColumn(title: "今日学习", value: snap.formattedStudyDuration)
                metricDivider
                metricColumn(title: "今日计划", value: "\(snap.todayPlansDone)/\(snap.todayPlansTotal)")
                metricDivider
                metricColumn(title: "连续打卡", value: "\(snap.streakDays) 天")
            }

            Rectangle()
                .fill(palette.line)
                .frame(height: 1)

            Button {
                if snap.checkedInToday {
                    onDismiss()
                    controller.showMainWindow(navigateTo: "calendar")
                } else {
                    controller.checkInToday()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: snap.checkedInToday ? "checkmark.seal.fill" : "sparkles")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(snap.checkedInToday ? "今日已打卡" : "今日打卡")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(snap.checkedInToday ? "已记录" : "一键打卡")
                        .font(.system(size: 11))
                        .foregroundStyle(snap.checkedInToday ? palette.sub : palette.brand)
                }
                .foregroundStyle(snap.checkedInToday ? palette.text : palette.brand)
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    (snap.checkedInToday ? palette.bg : palette.soft),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.line, lineWidth: 1)
        )
    }

    private func metricColumn(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(palette.sub)
        }
        .frame(maxWidth: .infinity)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(palette.line)
            .frame(width: 1, height: 24)
    }

    private var quickActionsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            actionTile(
                title: "打开自习室",
                systemImage: "macwindow",
                highlighted: false
            ) {
                onDismiss()
                controller.showMainWindow()
            }

            actionTile(
                title: "专注浮窗",
                systemImage: controller.isFloatingTimerVisible ? "pip.fill" : "pip",
                highlighted: controller.isFloatingTimerVisible
            ) {
                controller.toggleFloatingTimer()
            }

            actionTile(
                title: "添加计划",
                systemImage: "plus.circle",
                highlighted: false
            ) {
                onDismiss()
                controller.openDialog("plan")
            }

            actionTile(
                title: snap.dark ? "浅色模式" : "深色模式",
                systemImage: snap.dark ? "sun.max.fill" : "moon.fill",
                highlighted: false
            ) {
                controller.toggleTheme()
            }
        }
    }

    private func actionTile(
        title: String,
        systemImage: String,
        highlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(highlighted ? palette.solid : palette.brand)

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(highlighted ? palette.brand : palette.text)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background(
                highlighted ? palette.soft : palette.surface,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(highlighted ? palette.solid.opacity(0.6) : palette.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var footerBar: some View {
        HStack {
            if snap.pendingMistakesCount > 0 {
                Button {
                    onDismiss()
                    controller.showMainWindow(navigateTo: "mistakes")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "book.closed")
                            .font(.system(size: 10.5))
                        Text("待复习错题 \(snap.pendingMistakesCount)")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(palette.sub)
                }
                .buttonStyle(.plain)
            } else {
                Text("今日专注 \(snap.todayFocusCount) 次")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.sub)
            }

            Spacer()

            Button {
                onDismiss()
                controller.quitApp()
            } label: {
                Text("退出 CatchMoon")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.sub)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }
}
