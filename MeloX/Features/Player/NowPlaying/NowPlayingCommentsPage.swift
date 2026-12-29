import SwiftUI

struct NowPlayingCommentsPage: View {
    private enum CommentFilter: Hashable {
        case popular
        case latest
    }

    private struct LoadTaskKey: Equatable {
        let songID: Int
        let isActive: Bool
        let reloadToken: Int
    }

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(NeteaseAPI.self) private var api

    let song: Song
    let isActive: Bool

    @State private var loadedSongID: Int?
    @State private var selectedFilter: CommentFilter = .popular
    @State private var hotComments: [SongComment] = []
    @State private var comments: [SongComment] = []
    @State private var commentCount = 0
    @State private var phase: LoadingPhase = .loading
    @State private var hasMoreComments = false
    @State private var isLoadingMore = false
    @State private var paginationError: String?
    @State private var isRefreshing = false
    @State private var reloadToken = 0
    @State private var refreshRotationCount = 0

    @State private var expandedCommentIDs: Set<Int64> = []
    @State private var floorThreads: [Int64: SongCommentFloorThread] = [:]
    @State private var floorLoadingIDs: Set<Int64> = []
    @State private var floorErrorMessages: [Int64: String] = [:]
    @State private var floorTasks: [Int64: Task<Void, Never>] = [:]

    @Namespace private var filterNamespace

    private var effectiveFilter: CommentFilter {
        hotComments.isEmpty ? .latest : selectedFilter
    }

    private var loadTaskKey: LoadTaskKey {
        LoadTaskKey(songID: song.id, isActive: isActive, reloadToken: reloadToken)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.vertical, 8)
                .frame(height: 60)

            ScrollView {
                LazyVStack(spacing: 10) {
                    streamContent
                }
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                await loadComments(force: true)
            }
            .mask(verticalFadeMask)
        }
        .task(id: loadTaskKey) {
            if loadedSongID != song.id {
                resetStateForNewSong()
            }
            guard isActive else { return }
            if loadedSongID != song.id || reloadToken > 0 {
                await loadComments(force: loadedSongID == song.id)
            }
        }
        .onDisappear {
            cancelAllFloors()
        }
    }

    // MARK: - Top Header & Segmented Filter

    private var headerBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if !hotComments.isEmpty {
                    filterSwitcher
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "clock")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                        Text("ui.comments.latest")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .glassEffect(.clear, in: .capsule)
                }

                Spacer(minLength: 6)

                if commentCount > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.58))
                        Text(verbatim: compactCountText(commentCount))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(.white.opacity(0.08), in: .capsule)
                }

                Button {
                    refreshRotationCount += 1
                    reloadToken += 1
                } label: {
                    Group {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .symbolEffect(
                                    .rotate,
                                    value: accessibilityReduceMotion ? 0 : refreshRotationCount
                                )
                        }
                    }
                    .frame(width: 34, height: 34)
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.clear.interactive(), in: .circle)
                .disabled(isRefreshing || phase == .loading && loadedSongID == song.id && isActive)
                .accessibilityLabel(L10n.string("ui.common.reload"))
            }
        }
    }

    private var filterSwitcher: some View {
        HStack(spacing: 2) {
            filterButton(.popular, titleKey: "ui.comments.tab.popular")
            filterButton(.latest, titleKey: "ui.comments.tab.latest")
        }
        .padding(3)
        .frame(height: 36)
        .glassEffect(.clear.interactive(), in: .capsule)
    }

    private func filterButton(_ filter: CommentFilter, titleKey: LocalizedStringKey) -> some View {
        let isSelected = effectiveFilter == filter

        return Button {
            guard selectedFilter != filter else { return }
            withAnimation(
                accessibilityReduceMotion
                    ? nil
                    : .spring(response: 0.28, dampingFraction: 0.84)
            ) {
                selectedFilter = filter
            }
        } label: {
            Text(titleKey)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isSelected ? Color.black.opacity(0.86) : Color.white.opacity(0.78))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(.white.opacity(0.92))
                            .matchedGeometryEffect(id: "comments-filter-pill", in: filterNamespace)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Stream Content

    @ViewBuilder
    private var streamContent: some View {
        switch phase {
        case .loading where hotComments.isEmpty && comments.isEmpty:
            skeletonCards
        case .failed(let message) where hotComments.isEmpty && comments.isEmpty:
            errorStateCard(message: message)
        default:
            if hotComments.isEmpty && comments.isEmpty {
                emptyStateCard
            } else if effectiveFilter == .popular {
                ForEach(Array(hotComments.enumerated()), id: \.element.id) { index, comment in
                    NowPlayingCommentCard(
                        comment: comment,
                        isPopular: true,
                        showsHotBadge: index < 3,
                        thread: floorThreads[comment.id],
                        isLoadingFloor: floorLoadingIDs.contains(comment.id),
                        floorError: floorErrorMessages[comment.id],
                        isExpanded: expandedCommentIDs.contains(comment.id),
                        onToggleReplies: { toggleReplies(for: comment.id) },
                        onLoadMoreReplies: { loadMoreFloor(parentCommentID: comment.id) }
                    )
                }

                if !comments.isEmpty {
                    viewAllLatestButton
                        .padding(.top, 4)
                }
            } else {
                ForEach(comments) { comment in
                    NowPlayingCommentCard(
                        comment: comment,
                        isPopular: false,
                        showsHotBadge: false,
                        thread: floorThreads[comment.id],
                        isLoadingFloor: floorLoadingIDs.contains(comment.id),
                        floorError: floorErrorMessages[comment.id],
                        isExpanded: expandedCommentIDs.contains(comment.id),
                        onToggleReplies: { toggleReplies(for: comment.id) },
                        onLoadMoreReplies: { loadMoreFloor(parentCommentID: comment.id) }
                    )
                }

                if hasMoreComments || paginationError != nil {
                    loadMoreCard
                }
            }
        }
    }

    private var skeletonCards: some View {
        ForEach(0..<3, id: \.self) { index in
            NowPlayingCommentSkeletonCard(lineCount: index == 1 ? 3 : 2)
        }
    }

    private func errorStateCard(message: String) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.10))
                    .frame(width: 48, height: 48)
                Image(systemName: "exclamationmark.bubble")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
            }

            Text("ui.comments.load_failed")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.94))

            Text(verbatim: message)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.58))
                .multilineTextAlignment(.center)
                .lineLimit(3)

            Button {
                reloadToken += 1
            } label: {
                Text("ui.common.retry")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.glass(.clear))
            .buttonBorderShape(.capsule)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 36)
        .background(cardSurface(isPopular: false))
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.09))
                    .frame(width: 52, height: 52)
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }

            Text("ui.comments.empty")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.90))

            Text("ui.comments.empty.subtitle")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.52))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 44)
        .background(cardSurface(isPopular: false))
    }

    private var viewAllLatestButton: some View {
        Button {
            withAnimation(
                accessibilityReduceMotion
                    ? nil
                    : .spring(response: 0.28, dampingFraction: 0.84)
            ) {
                selectedFilter = .latest
            }
        } label: {
            HStack(spacing: 6) {
                Text(
                    commentCount > 0
                        ? L10n.format("ui.comments.view_all_latest", commentCount)
                        : L10n.string("ui.comments.latest")
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.white.opacity(0.10), in: .capsule)
            .overlay {
                Capsule()
                    .stroke(.white.opacity(0.16), lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private var loadMoreCard: some View {
        Group {
            if let paginationError {
                Button {
                    Task { await loadMoreComments() }
                } label: {
                    VStack(spacing: 4) {
                        Label("ui.comments.reload_more", systemImage: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.90))
                        Text(verbatim: paginationError)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.54))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 16)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white.opacity(0.82))
                    Text("ui.comments.loading_more")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.64))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .task {
                    await loadMoreComments()
                }
            }
        }
    }

    private var verticalFadeMask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 10)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
        }
    }

    private func cardSurface(isPopular: Bool) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(.white.opacity(isPopular ? 0.095 : 0.07))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.18), .white.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.6
                    )
                    .allowsHitTesting(false)
            }
    }

    // MARK: - Networking

    private func resetStateForNewSong() {
        cancelAllFloors()
        expandedCommentIDs.removeAll()
        floorThreads.removeAll()
        floorErrorMessages.removeAll()
        hotComments = []
        comments = []
        commentCount = 0
        hasMoreComments = false
        paginationError = nil
        selectedFilter = .popular
        phase = .loading
    }

    private func loadComments(force: Bool = false) async {
        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled || MeloXDesignPreview.isBatchSnapshotEnabled {
            let sample = MeloXDesignPreview.sampleComments(for: song)
            hotComments = sample.hot
            comments = sample.latest
            commentCount = sample.total
            hasMoreComments = false
            paginationError = nil
            floorThreads = sample.sampleThread
            if let firstThreadID = sample.sampleThread.keys.first {
                expandedCommentIDs = [firstThreadID]
            }
            loadedSongID = song.id
            selectedFilter = hotComments.isEmpty ? .latest : .popular
            phase = .loaded
            isRefreshing = false
            return
        }
        #endif

        if loadedSongID == song.id && !force && phase == .loaded {
            return
        }

        if force && (!hotComments.isEmpty || !comments.isEmpty) {
            isRefreshing = true
        } else {
            phase = .loading
        }
        defer { isRefreshing = false }

        paginationError = nil
        cancelAllFloors()
        expandedCommentIDs.removeAll()
        floorThreads.removeAll()
        floorErrorMessages.removeAll()

        let requestedSongID = song.id
        do {
            let response = try await api.songComments(id: requestedSongID)
            try Task.checkCancellation()
            guard song.id == requestedSongID else { return }
            hotComments = response.hotComments
            comments = response.comments
            commentCount = response.total
            hasMoreComments = response.more && !response.comments.isEmpty
            loadedSongID = requestedSongID
            if response.hotComments.isEmpty {
                selectedFilter = .latest
            } else if !force {
                selectedFilter = .popular
            }
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            guard song.id == requestedSongID else { return }
            if hotComments.isEmpty && comments.isEmpty {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func loadMoreComments() async {
        #if DEBUG && targetEnvironment(simulator)
        if MeloXDesignPreview.isEnabled || MeloXDesignPreview.isBatchSnapshotEnabled {
            return
        }
        #endif

        guard hasMoreComments, !isLoadingMore else { return }
        isLoadingMore = true
        paginationError = nil
        defer { isLoadingMore = false }

        let requestedSongID = song.id
        do {
            let beforeTime = comments.count >= 5_000
                ? Int64(comments.last?.time ?? 0)
                : 0
            let response = try await api.songComments(
                id: requestedSongID,
                offset: comments.count,
                beforeTime: beforeTime
            )
            try Task.checkCancellation()
            guard song.id == requestedSongID else { return }
            let loadedIDs = Set(comments.map(\.id))
            let newComments = response.comments.filter { !loadedIDs.contains($0.id) }
            comments.append(contentsOf: newComments)
            commentCount = response.total
            hasMoreComments = response.more && !newComments.isEmpty
        } catch is CancellationError {
            return
        } catch {
            guard song.id == requestedSongID else { return }
            paginationError = error.localizedDescription
        }
    }

    private func toggleReplies(for commentID: Int64) {
        withAnimation(accessibilityReduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.85)) {
            if expandedCommentIDs.contains(commentID) {
                expandedCommentIDs.remove(commentID)
                cancelFloor(parentCommentID: commentID)
            } else {
                expandedCommentIDs.insert(commentID)
                loadFloor(parentCommentID: commentID)
            }
        }
    }

    private func loadFloor(parentCommentID: Int64) {
        guard floorThreads[parentCommentID] == nil,
              !floorLoadingIDs.contains(parentCommentID) else { return }
        floorLoadingIDs.insert(parentCommentID)
        floorErrorMessages[parentCommentID] = nil
        let songID = song.id
        floorTasks[parentCommentID] = Task { @MainActor in
            defer { floorLoadingIDs.remove(parentCommentID) }
            do {
                let response = try await api.songCommentReplies(
                    songID: songID,
                    parentCommentID: parentCommentID
                )
                try Task.checkCancellation()
                guard song.id == songID else { return }
                floorThreads[parentCommentID] = SongCommentFloorThread(
                    parentCommentID: parentCommentID,
                    ownerComment: response.data.ownerComment,
                    comments: response.data.comments,
                    hasMore: response.data.hasMore && !response.data.comments.isEmpty,
                    totalCount: response.data.totalCount
                )
            } catch is CancellationError {
                return
            } catch {
                guard song.id == songID else { return }
                floorErrorMessages[parentCommentID] = error.localizedDescription
            }
        }
    }

    private func loadMoreFloor(parentCommentID: Int64) {
        guard let thread = floorThreads[parentCommentID],
              thread.hasMore,
              !floorLoadingIDs.contains(parentCommentID) else { return }
        floorLoadingIDs.insert(parentCommentID)
        floorErrorMessages[parentCommentID] = nil
        let songID = song.id
        let time = Int64(thread.comments.last?.time ?? -1)
        floorTasks[parentCommentID] = Task { @MainActor in
            defer { floorLoadingIDs.remove(parentCommentID) }
            do {
                let response = try await api.songCommentReplies(
                    songID: songID,
                    parentCommentID: parentCommentID,
                    time: time
                )
                try Task.checkCancellation()
                guard song.id == songID,
                      var current = floorThreads[parentCommentID] else { return }
                let loadedIDs = Set(current.comments.map(\.id))
                let newReplies = response.data.comments.filter { !loadedIDs.contains($0.id) }
                current.comments.append(contentsOf: newReplies)
                current.totalCount = response.data.totalCount
                current.hasMore = response.data.hasMore && !newReplies.isEmpty
                floorThreads[parentCommentID] = current
            } catch is CancellationError {
                return
            } catch {
                guard song.id == songID else { return }
                floorErrorMessages[parentCommentID] = error.localizedDescription
            }
        }
    }

    private func cancelFloor(parentCommentID: Int64) {
        floorTasks[parentCommentID]?.cancel()
        floorTasks[parentCommentID] = nil
        floorLoadingIDs.remove(parentCommentID)
    }

    private func cancelAllFloors() {
        for task in floorTasks.values {
            task.cancel()
        }
        floorTasks.removeAll()
        floorLoadingIDs.removeAll()
    }
}

// MARK: - Redesigned Translucent Comment Card

private struct NowPlayingCommentCard: View {
    let comment: SongComment
    let isPopular: Bool
    let showsHotBadge: Bool
    let thread: SongCommentFloorThread?
    let isLoadingFloor: Bool
    let floorError: String?
    let isExpanded: Bool
    let onToggleReplies: () -> Void
    let onLoadMoreReplies: () -> Void

    private var replyingTo: SongCommentReply? {
        guard let reply = comment.replies.first else { return nil }
        let text = reply.displayContent
        guard !text.isEmpty else { return nil }
        return reply
    }

    private var metadataLine: String {
        var parts: [String] = []
        let date = commentDateText(for: comment)
        if !date.isEmpty {
            parts.append(date)
        }
        if let location = comment.ipLocation?.location, !location.isEmpty {
            parts.append(location)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header row
            HStack(alignment: .center, spacing: 10) {
                ArtworkImage(url: comment.user.artworkURL, cornerRadius: 1_000)
                    .frame(width: 32, height: 32)
                    .overlay {
                        Circle()
                            .strokeBorder(.white.opacity(0.22), lineWidth: 0.6)
                            .allowsHitTesting(false)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(comment.user.nickname)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)

                        if showsHotBadge {
                            HStack(spacing: 2.5) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("ui.comments.badge.hot")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.56))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Color(red: 1.0, green: 0.62, blue: 0.30).opacity(0.18),
                                in: .capsule
                            )
                        }
                    }

                    if !metadataLine.isEmpty {
                        Text(verbatim: metadataLine)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.48))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                if comment.likedCount > 0 {
                    likePill(count: comment.likedCount, isLiked: comment.isLiked)
                }
            }

            // Full-width comment body
            Text(comment.displayContent)
                .font(.system(size: 14.5))
                .lineSpacing(4)
                .foregroundStyle(.white.opacity(0.94))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            // Quoted reply callout
            if let replyingTo {
                HStack(alignment: .top, spacing: 8) {
                    Capsule()
                        .fill(.white.opacity(0.32))
                        .frame(width: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "@\(replyingTo.user?.nickname ?? L10n.string("ui.metadata.netease_user"))")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.74))
                            .lineLimit(1)
                        Text(replyingTo.displayContent)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.56))
                            .lineLimit(2)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Inline floor replies toggle & expanded thread
            if comment.replyCount > 0 {
                Button(action: onToggleReplies) {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.left")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(
                            isExpanded
                                ? L10n.string("ui.comments.collapse_replies")
                                : L10n.format("ui.comments.replies.count", comment.replyCount)
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.09), in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.format("ui.comments.open_replies_hint", comment.replyCount))

                if isExpanded {
                    floorRepliesThread
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(isPopular ? 0.095 : 0.07))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.18), .white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.6
                )
                .allowsHitTesting(false)
        }
    }

    private func likePill(count: Int, isLiked: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                .font(.system(size: 10.5, weight: .semibold))
            Text(verbatim: compactCountText(count))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(isLiked ? Color.pink.opacity(0.95) : .white.opacity(0.60))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.white.opacity(isLiked ? 0.14 : 0.07), in: .capsule)
        .lineLimit(1)
    }

    private var floorRepliesThread: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(.white.opacity(0.18))
                .frame(width: 1.5)

            VStack(alignment: .leading, spacing: 10) {
                if let thread {
                    if thread.comments.isEmpty && !isLoadingFloor {
                        Text("ui.comments.replies.empty")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.48))
                    }

                    ForEach(thread.comments) { reply in
                        floorReplyRow(
                            reply,
                            floorOwnerUserID: thread.ownerComment?.user.id
                        )
                    }

                    if thread.hasMore {
                        if isLoadingFloor {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white.opacity(0.76))
                        } else {
                            Button(action: onLoadMoreReplies) {
                                Text("ui.comments.replies.load_more")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.78))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.white.opacity(0.08), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if isLoadingFloor {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white.opacity(0.76))
                        Text("ui.comments.loading")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.56))
                    }
                }

                if let floorError, !floorError.isEmpty {
                    Text(verbatim: floorError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.60))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 6)
        .padding(.top, 2)
    }

    private func floorReplyRow(_ reply: SongComment, floorOwnerUserID: Int?) -> some View {
        let nestedReply: SongCommentReply? = {
            guard let first = reply.replies.first else { return nil }
            if let floorOwnerUserID, first.user?.id == floorOwnerUserID {
                return nil
            }
            return first.displayContent.isEmpty ? nil : first
        }()

        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 7) {
                ArtworkImage(url: reply.user.artworkURL, cornerRadius: 1_000)
                    .frame(width: 22, height: 22)
                    .overlay {
                        Circle()
                            .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }

                Text(reply.user.nickname)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(1)

                let date = commentDateText(for: reply)
                if !date.isEmpty {
                    Text(verbatim: date)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if reply.likedCount > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: reply.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(verbatim: compactCountText(reply.likedCount))
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    }
                    .foregroundStyle(reply.isLiked ? Color.pink.opacity(0.95) : .white.opacity(0.48))
                }
            }

            if let nestedReply {
                Text(
                    verbatim: L10n.format(
                        "ui.comments.replying_to",
                        nestedReply.user?.nickname ?? L10n.string("ui.metadata.netease_user"),
                        nestedReply.displayContent
                    )
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.50))
                .lineLimit(1)
                .padding(.leading, 29)
            }

            Text(reply.displayContent)
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(.white.opacity(0.88))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 29)
        }
    }
}

private struct NowPlayingCommentSkeletonCard: View {
    let lineCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(.white.opacity(0.12))
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 5) {
                    Capsule()
                        .fill(.white.opacity(0.14))
                        .frame(width: 96, height: 10)
                    Capsule()
                        .fill(.white.opacity(0.08))
                        .frame(width: 64, height: 8)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 7) {
                ForEach(0..<lineCount, id: \.self) { idx in
                    Capsule()
                        .fill(.white.opacity(0.10))
                        .frame(
                            maxWidth: idx == lineCount - 1 ? 190 : .infinity,
                            alignment: .leading
                        )
                        .frame(height: 11)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .redacted(reason: .placeholder)
    }
}

// MARK: - Formatting Helpers

private func commentDateText(for comment: SongComment) -> String {
    if let description = comment.timeDescription, !description.isEmpty {
        return description
    }
    guard let time = comment.time else { return "" }
    return Date(timeIntervalSince1970: time / 1_000).formatted(
        .dateTime.year().month().day().locale(L10n.locale)
    )
}

private func compactCountText(_ count: Int) -> String {
    let localeID = L10n.locale.identifier.lowercased()
    if localeID.hasPrefix("zh") {
        if count >= 10_000 {
            let value = Double(count) / 10_000.0
            let formatted = value >= 100
                ? String(format: "%.0f", value)
                : String(format: "%.1f", value)
            let trimmed = formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted
            return "\(trimmed)万"
        }
        return count.formatted(.number.locale(L10n.locale))
    }

    if count >= 1_000_000 {
        let value = Double(count) / 1_000_000.0
        let formatted = String(format: "%.1f", value)
        let trimmed = formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted
        return "\(trimmed)M"
    }
    if count >= 1_000 {
        let value = Double(count) / 1_000.0
        let formatted = value >= 100
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
        let trimmed = formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted
        return "\(trimmed)K"
    }
    return count.formatted(.number.locale(L10n.locale))
}
