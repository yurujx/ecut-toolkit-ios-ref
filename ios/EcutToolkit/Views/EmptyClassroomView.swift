import SwiftUI

struct EmptyClassroomView: View {
    @Environment(EcutViewModel.self) private var viewModel

    @State private var showCustomTimePanel = false

    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]
    private let quickPresets: [(key: String, label: String)] = [
        ("now", "现在空闲"),
        ("morning", "今天上午"),
        ("afternoon", "今天下午"),
        ("evening", "今天晚上"),
        ("tomorrow", "明天")
    ]
    private let quickSectionBlocks: [(secs: [Int], label: String)] = [
        ([1, 2], "1-2节"),
        ([3, 4], "3-4节"),
        ([5, 6], "5-6节"),
        ([7, 8], "7-8节"),
        ([9, 10], "9-10节"),
        ([11, 12], "11-12节")
    ]
    private let simpleCategories: [(id: String, label: String)] = [
        ("1", "多媒体教室"),
        ("", "全部类型"),
        ("2", "普通教室"),
        ("9", "机房"),
        ("3", "语音室")
    ]
    private let seatFilterOptions: [(seats: Int, label: String)] = [
        (0, "不限座位"),
        (50, "≥50座"),
        (80, "≥80座"),
        (120, "≥120座")
    ]

    private var filteredAndGrouped: [(building: String, rooms: [EmptyClassroomItem])] {
        let q = viewModel.emptyKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = viewModel.emptyClassrooms.filter { room in
            let passSeats = viewModel.emptyMinSeats <= 0 || room.seats >= viewModel.emptyMinSeats
            let passKw = q.isEmpty
                || room.name.lowercased().contains(q)
                || room.building.lowercased().contains(q)
                || room.code.lowercased().contains(q)
            return passSeats && passKw
        }
        let grouped = Dictionary(grouping: filtered) { $0.building.isEmpty ? "其他教学楼" : $0.building }
        return grouped.map { (building: $0.key, rooms: $0.value.sorted { $0.name < $1.name }) }
            .sorted { $0.rooms.count > $1.rooms.count }
    }

    private var sectionSummary: String {
        let secs = viewModel.emptySections.sorted()
        if secs.count >= 2 { return "第\(secs.first!)-\(secs.last!)节" }
        if let first = secs.first { return "第\(first)节" }
        return "未选节次"
    }

    var body: some View {
        @Bindable var vm = viewModel

        VStack(spacing: 0) {
            // Top Summary Strip
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "door.left.hand.open")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(EcutTheme.brandPrimary)
                    Text("第\(viewModel.emptyWeek)周 · 周\(dayLabels[max(0, min(6, viewModel.emptyDay - 1))]) · \(sectionSummary)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(EcutTheme.brandPrimary)
                        .lineLimit(1)
                }
                Spacer()
                CompactConnectionStatusPill()
                Button {
                    viewModel.queryEmptyRoomsNow()
                } label: {
                    if viewModel.isQueryingEmptyRooms {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EcutTheme.brandPrimary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(EcutTheme.cardSurface)

            Divider().overlay(EcutTheme.borderSubtle)

            // Filter Controls Card
            VStack(spacing: 8) {
                // Row 1: Quick Time Presets
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickPresets, id: \.key) { item in
                            let active = viewModel.emptyPreset == item.key && !showCustomTimePanel
                            Button {
                                showCustomTimePanel = false
                                viewModel.selectEmptyRoomPreset(item.key)
                            } label: {
                                Text(item.label)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(active ? .white : EcutTheme.textSecondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(active ? EcutTheme.brandPrimary : EcutTheme.cardSecondary)
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showCustomTimePanel.toggle() }
                        } label: {
                            Text("自定义")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(showCustomTimePanel || viewModel.emptyPreset == "custom" ? .white : EcutTheme.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(showCustomTimePanel || viewModel.emptyPreset == "custom" ? EcutTheme.brandPrimary : EcutTheme.cardSecondary)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Row 2: 1-Tap Quick Section Pairs
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(quickSectionBlocks, id: \.label) { block in
                            let active = viewModel.emptySections == block.secs
                            Button {
                                showCustomTimePanel = false
                                viewModel.selectEmptyRoomQuickSections(block.secs)
                            } label: {
                                Text(block.label)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(active ? EcutTheme.proOrange : EcutTheme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? EcutTheme.proOrange.opacity(0.15) : EcutTheme.cardSecondary.opacity(0.6))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(active ? EcutTheme.proOrange.opacity(0.6) : .clear, lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if showCustomTimePanel {
                    VStack(spacing: 8) {
                        HStack {
                            Stepper("第 \(vm.emptyWeek) 周", value: $vm.emptyWeek, in: 1...max(1, viewModel.totalWeeks))
                                .font(.caption.weight(.semibold))
                            Picker("星期", selection: $vm.emptyDay) {
                                ForEach(1...7, id: \.self) { d in Text("周\(dayLabels[d - 1])").tag(d) }
                            }
                            .pickerStyle(.menu)
                        }
                        Button("按自定义时间查询") {
                            viewModel.emptyPreset = "custom"
                            viewModel.queryEmptyRoomsNow()
                        }
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(EcutTheme.brandPrimary))
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(EcutTheme.cardSecondary.opacity(0.55)))
                }

                // Row 3: Campus, Building & Category Filters
                if let meta = viewModel.emptyRoomMeta {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Menu {
                                Button("全部校区") { viewModel.changeEmptyRoomCampus("") }
                                ForEach(meta.campuses) { c in
                                    Button(c.label) { viewModel.changeEmptyRoomCampus(c.value) }
                                }
                            } label: {
                                let label = meta.campuses.first(where: { $0.value == viewModel.emptyCampusId })?.label ?? "全部校区"
                                dropdownChip(icon: "building.2", text: label, active: !viewModel.emptyCampusId.isEmpty)
                            }

                            Menu {
                                Button("全部教学楼") {
                                    viewModel.emptyBuildingId = ""
                                    viewModel.queryEmptyRoomsNow()
                                }
                                ForEach(meta.buildings) { b in
                                    Button(b.label) {
                                        viewModel.emptyBuildingId = b.value
                                        viewModel.queryEmptyRoomsNow()
                                    }
                                }
                            } label: {
                                let label = meta.buildings.first(where: { $0.value == viewModel.emptyBuildingId })?.label ?? "全部教学楼"
                                dropdownChip(icon: "building", text: label, active: !viewModel.emptyBuildingId.isEmpty)
                            }

                            ForEach(simpleCategories, id: \.id) { cat in
                                let active = viewModel.emptyCategoryId == cat.id
                                Button {
                                    viewModel.emptyCategoryId = cat.id
                                    viewModel.queryEmptyRoomsNow()
                                } label: {
                                    Text(cat.label)
                                        .font(.caption2.weight(active ? .bold : .medium))
                                        .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(active ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSecondary.opacity(0.6))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Row 4: Seat Filter + Keyword Search
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption2)
                            .foregroundStyle(EcutTheme.textTertiary)
                        TextField("搜索教室/楼号", text: $vm.emptyKeyword)
                            .font(.caption)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(EcutTheme.cardSecondary.opacity(0.7)))

                    Menu {
                        ForEach(seatFilterOptions, id: \.seats) { opt in
                            Button(opt.label) { viewModel.emptyMinSeats = opt.seats }
                        }
                    } label: {
                        let lbl = seatFilterOptions.first(where: { $0.seats == viewModel.emptyMinSeats })?.label ?? "不限座位"
                        dropdownChip(icon: "chair.lounge", text: lbl, active: viewModel.emptyMinSeats > 0)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(EcutTheme.cardSurface)

            Divider().overlay(EcutTheme.borderSubtle)

            // Results Area
            Group {
                if viewModel.emptyRoomMeta == nil && !viewModel.isQueryingEmptyRooms {
                    ScrollView {
                        EmptySyncStateCard(
                            icon: "door.left.hand.open",
                            title: "查询校园空闲教室",
                            subtitle: "支持一键查看「现在空闲」、今天上午/下午/晚上与明天，自动按校区、教学楼分组并支持座位数筛选。",
                            buttonLabel: viewModel.hasLiveJwglxtSession ? "立即加载并查询当前空教室" : (viewModel.autoLoginEnabled && viewModel.hasSavedCredentials() ? "自动登录教务并查询" : "登录教务并自动查询"),
                            onAction: { viewModel.loadEmptyRoomMeta() }
                        )
                        .padding(.top, 24)
                    }
                } else if viewModel.isQueryingEmptyRooms && viewModel.emptyClassrooms.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在实时查询空闲教室…")
                            .font(.caption)
                            .foregroundStyle(EcutTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredAndGrouped.isEmpty {
                    ContentUnavailableView("暂无符合条件的空闲教室", systemImage: "magnifyingglass", description: Text("尝试调整时间段、教学楼或放宽座位数门槛"))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            HStack {
                                Text("共 \(filteredAndGrouped.reduce(0) { $0 + $1.rooms.count }) 间空闲教室 · 分布在 \(filteredAndGrouped.count) 栋教学楼")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(EcutTheme.textSecondary)
                                Spacer()
                            }
                            .padding(.horizontal, 4)

                            ForEach(filteredAndGrouped, id: \.building) { group in
                                DisclosureGroup {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 8)], spacing: 8) {
                                        ForEach(group.rooms) { room in
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(alignment: .top, spacing: 6) {
                                                    Text(room.name)
                                                        .font(.subheadline.weight(.bold))
                                                        .foregroundStyle(EcutTheme.textPrimary)
                                                        .multilineTextAlignment(.leading)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                        .layoutPriority(1)
                                                    Spacer(minLength: 4)
                                                    if room.seats > 0 {
                                                        Text("\(room.seats)座")
                                                            .font(.caption2.weight(.bold))
                                                            .foregroundStyle(EcutTheme.proGreen)
                                                            .fixedSize(horizontal: true, vertical: false)
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 2)
                                                            .background(RoundedRectangle(cornerRadius: 4).fill(EcutTheme.proGreen.opacity(0.12)))
                                                    }
                                                }
                                                Text("\(room.category.isEmpty ? "教室" : room.category)\(room.floor.isEmpty ? "" : " · \(room.floor)楼")")
                                                    .font(.caption2)
                                                    .foregroundStyle(EcutTheme.textTertiary)
                                                    .lineLimit(2)
                                            }
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                            .padding(9)
                                            .ecutCard(cornerRadius: 10, background: EcutTheme.cardSecondary.opacity(0.5))
                                        }
                                    }
                                    .padding(.top, 8)
                                } label: {
                                    HStack {
                                        Image(systemName: "building.2.fill")
                                            .font(.caption)
                                            .foregroundStyle(EcutTheme.brandPrimary)
                                        Text(group.building)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(EcutTheme.textPrimary)
                                        Spacer()
                                        Text("\(group.rooms.count) 间")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(EcutTheme.brandPrimary)
                                    }
                                }
                                .padding(12)
                                .ecutCard(cornerRadius: 13)
                            }
                        }
                        .padding(12)
                    }
                }
            }
        }
        .background(EcutTheme.canvasBg)
        .onAppear {
            viewModel.initEmptyClassroomFinderIfNeeded()
        }
    }

    private func dropdownChip(icon: String, text: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8))
        }
        .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(active ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSecondary.opacity(0.7))
        )
    }
}
