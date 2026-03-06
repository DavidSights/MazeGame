//
//  ContentView.swift
//  MazeGame
//
//  Created by David on 3/5/26.
//

import SwiftUI

struct ContentView: View {
    @AppStorage("hasCompletedFirstGame") private var hasCompletedFirstGame = false

    @State private var difficulty: Difficulty = .medium
    @State private var maze: Maze = Maze(rows: Difficulty.medium.gridSize, cols: Difficulty.medium.gridSize)
    @State private var playerPosition = GridPoint(row: 0, col: 0)
    @State private var moveCount = 0
    @State private var elapsedBeforeCurrentRun: TimeInterval = 0
    @State private var currentRunStartDate: Date?
    @State private var gamePhase: GamePhase = .ready
    @State private var showingSettings = false
    @State private var showingPauseMenu = false
    @State private var showingWinAlert = false
    @State private var dragTranslation: CGSize = .zero

    private var hasWon: Bool {
        gamePhase == .won
    }

    var body: some View {
        VStack(spacing: 16) {
            header
            mazeBoard
            controls
        }
        .padding()
        .onAppear {
            resetGame(newMaze: true, startImmediately: false)
        }
        .onChange(of: difficulty) {
            resetGame(newMaze: true, startImmediately: false)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(difficulty: $difficulty)
        }
        .confirmationDialog("Paused", isPresented: $showingPauseMenu, titleVisibility: .visible) {
            Button("Resume") {
                resumeGame()
            }
            Button("Restart") {
                restartCurrentMaze()
            }
            Button("New Maze") {
                resetGame(newMaze: true, startImmediately: false)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Resume when you are ready, or reset your run.")
        }
        .alert("You Escaped!", isPresented: $showingWinAlert) {
            Button("New Maze") {
                resetGame(newMaze: true, startImmediately: false)
            }
        } message: {
            Text("Moves: \(moveCount) • Time: \(formattedElapsedTime)")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Maze Game")
                    .font(.title2.bold())
                Spacer()
                Button {
                    showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                if gamePhase == .running || gamePhase == .paused {
                    Button {
                        if gamePhase == .running {
                            pauseGame()
                        }
                        showingPauseMenu = true
                    } label: {
                        Image(systemName: "pause.circle")
                    }
                }
                Button("New Maze") {
                    resetGame(newMaze: true, startImmediately: false)
                }
            }

            HStack {
                Label("Moves: \(moveCount)", systemImage: "figure.walk")
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Label(formattedElapsedTime, systemImage: "timer")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if gamePhase == .ready {
                Text("Tap Start when you are ready")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.15), in: Capsule())
            } else if !hasCompletedFirstGame {
                Text("Swipe to move")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.15), in: Capsule())
            }
        }
    }

    private var mazeBoard: some View {
        GeometryReader { geometry in
            let boardSide = min(geometry.size.width, geometry.size.height)
            let cellSize = boardSide / CGFloat(maze.cols)

            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color(.secondarySystemBackground))
                    .frame(width: boardSide, height: boardSide)

                Rectangle()
                    .fill(Color.green.opacity(0.3))
                    .frame(width: cellSize, height: cellSize)
                    .offset(x: CGFloat(maze.goal.col) * cellSize,
                            y: CGFloat(maze.goal.row) * cellSize)

                ForEach(0..<maze.rows, id: \.self) { row in
                    ForEach(0..<maze.cols, id: \.self) { col in
                        Path { path in
                            let x = CGFloat(col) * cellSize
                            let y = CGFloat(row) * cellSize

                            if maze.hasWall(at: GridPoint(row: row, col: col), direction: .up) {
                                path.move(to: CGPoint(x: x, y: y))
                                path.addLine(to: CGPoint(x: x + cellSize, y: y))
                            }
                            if maze.hasWall(at: GridPoint(row: row, col: col), direction: .right) {
                                path.move(to: CGPoint(x: x + cellSize, y: y))
                                path.addLine(to: CGPoint(x: x + cellSize, y: y + cellSize))
                            }
                            if maze.hasWall(at: GridPoint(row: row, col: col), direction: .down) {
                                path.move(to: CGPoint(x: x, y: y + cellSize))
                                path.addLine(to: CGPoint(x: x + cellSize, y: y + cellSize))
                            }
                            if maze.hasWall(at: GridPoint(row: row, col: col), direction: .left) {
                                path.move(to: CGPoint(x: x, y: y))
                                path.addLine(to: CGPoint(x: x, y: y + cellSize))
                            }
                        }
                        .stroke(.primary, lineWidth: 2)
                    }
                }

                Circle()
                    .fill(Color.blue)
                    .frame(width: cellSize * 0.55, height: cellSize * 0.55)
                    .offset(
                        x: CGFloat(playerPosition.col) * cellSize + (cellSize * 0.225) + playerDragOffset(cellSize: cellSize).width,
                        y: CGFloat(playerPosition.row) * cellSize + (cellSize * 0.225) + playerDragOffset(cellSize: cellSize).height
                    )
                    .animation(.easeInOut(duration: 0.12), value: playerPosition)
            }
            .frame(width: boardSide, height: boardSide)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard gamePhase == .running else { return }
                        dragTranslation = constrainedDragTranslation(for: gesture.translation, cellSize: cellSize)
                    }
                    .onEnded { gesture in
                        guard gamePhase == .running else {
                            dragTranslation = .zero
                            return
                        }

                        let finalTranslation = constrainedDragTranslation(for: gesture.translation, cellSize: cellSize)
                        dragTranslation = .zero

                        guard let direction = dominantDirection(from: finalTranslation) else { return }
                        guard directionalDistance(from: finalTranslation, in: direction) >= cellSize else { return }
                        movePlayer(in: direction, animated: false)
                    }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if gamePhase == .ready {
                Button("Start") {
                    startGame()
                }
                .buttonStyle(.borderedProminent)
            } else if gamePhase == .paused {
                Button("Resume") {
                    resumeGame()
                }
                .buttonStyle(.borderedProminent)
            }

            Text("Reach the green square")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var elapsedTime: TimeInterval {
        let runningSegment: TimeInterval
        if gamePhase == .running, let currentRunStartDate {
            runningSegment = Date().timeIntervalSince(currentRunStartDate)
        } else {
            runningSegment = 0
        }

        return elapsedBeforeCurrentRun + runningSegment
    }

    private var formattedElapsedTime: String {
        let seconds = Int(elapsedTime)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func startGame() {
        guard gamePhase == .ready else { return }
        currentRunStartDate = Date()
        gamePhase = .running
    }

    private func pauseGame() {
        guard gamePhase == .running, let currentRunStartDate else { return }
        elapsedBeforeCurrentRun += Date().timeIntervalSince(currentRunStartDate)
        self.currentRunStartDate = nil
        dragTranslation = .zero
        gamePhase = .paused
    }

    private func resumeGame() {
        guard gamePhase == .paused else { return }
        currentRunStartDate = Date()
        gamePhase = .running
    }

    private func restartCurrentMaze() {
        resetGame(newMaze: false, startImmediately: false)
    }

    private func dominantDirection(from translation: CGSize) -> Direction? {
        let horizontal = translation.width
        let vertical = translation.height

        guard horizontal != 0 || vertical != 0 else { return nil }

        if abs(horizontal) > abs(vertical) {
            return horizontal > 0 ? .right : .left
        } else {
            return vertical > 0 ? .down : .up
        }
    }

    private func constrainedDragTranslation(for translation: CGSize, cellSize: CGFloat) -> CGSize {
        guard let direction = dominantDirection(from: translation) else { return .zero }
        guard maze.canMove(from: playerPosition, in: direction) else { return .zero }

        switch direction {
        case .left:
            return CGSize(width: max(translation.width, -cellSize), height: 0)
        case .right:
            return CGSize(width: min(translation.width, cellSize), height: 0)
        case .up:
            return CGSize(width: 0, height: max(translation.height, -cellSize))
        case .down:
            return CGSize(width: 0, height: min(translation.height, cellSize))
        }
    }

    private func directionalDistance(from translation: CGSize, in direction: Direction) -> CGFloat {
        switch direction {
        case .left:
            return max(-translation.width, 0)
        case .right:
            return max(translation.width, 0)
        case .up:
            return max(-translation.height, 0)
        case .down:
            return max(translation.height, 0)
        }
    }

    private func playerDragOffset(cellSize: CGFloat) -> CGSize {
        constrainedDragTranslation(for: dragTranslation, cellSize: cellSize)
    }

    private func movePlayer(in direction: Direction, animated: Bool = true) {
        guard gamePhase == .running else { return }
        guard maze.canMove(from: playerPosition, in: direction) else { return }

        if animated {
            withAnimation(.easeInOut(duration: 0.12)) {
                playerPosition = playerPosition.moved(in: direction)
            }
        } else {
            playerPosition = playerPosition.moved(in: direction)
        }
        moveCount += 1

        if playerPosition == maze.goal {
            if let currentRunStartDate {
                elapsedBeforeCurrentRun += Date().timeIntervalSince(currentRunStartDate)
            }
            currentRunStartDate = nil
            gamePhase = .won
            showingWinAlert = true

            if !hasCompletedFirstGame {
                hasCompletedFirstGame = true
            }
        }
    }

    private func resetGame(newMaze: Bool, startImmediately: Bool) {
        if newMaze {
            maze = Maze(rows: difficulty.gridSize, cols: difficulty.gridSize)
        }

        playerPosition = maze.start
        moveCount = 0
        elapsedBeforeCurrentRun = 0
        currentRunStartDate = startImmediately ? Date() : nil
        dragTranslation = .zero
        gamePhase = startImmediately ? .running : .ready
        showingWinAlert = false
        showingPauseMenu = false
    }
}

private enum GamePhase {
    case ready
    case running
    case paused
    case won
}

private struct SettingsView: View {
    @Binding var difficulty: Difficulty
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Picker("Difficulty", selection: $difficulty) {
                    ForEach(Difficulty.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.inline)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private enum Difficulty: String, CaseIterable, Identifiable {
    case easy
    case medium
    case hard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .easy:
            return "Easy"
        case .medium:
            return "Medium"
        case .hard:
            return "Hard"
        }
    }

    var gridSize: Int {
        switch self {
        case .easy:
            return 8
        case .medium:
            return 12
        case .hard:
            return 18
        }
    }
}

private struct GridPoint: Hashable {
    let row: Int
    let col: Int

    func moved(in direction: Direction) -> GridPoint {
        GridPoint(row: row + direction.rowDelta, col: col + direction.colDelta)
    }
}

private enum Direction: CaseIterable {
    case up
    case right
    case down
    case left

    var rowDelta: Int {
        switch self {
        case .up:
            return -1
        case .right, .left:
            return 0
        case .down:
            return 1
        }
    }

    var colDelta: Int {
        switch self {
        case .left:
            return -1
        case .up, .down:
            return 0
        case .right:
            return 1
        }
    }

    var opposite: Direction {
        switch self {
        case .up:
            return .down
        case .right:
            return .left
        case .down:
            return .up
        case .left:
            return .right
        }
    }
}

private struct CellWalls {
    var up = true
    var right = true
    var down = true
    var left = true

    mutating func remove(_ direction: Direction) {
        switch direction {
        case .up:
            up = false
        case .right:
            right = false
        case .down:
            down = false
        case .left:
            left = false
        }
    }

    func contains(_ direction: Direction) -> Bool {
        switch direction {
        case .up:
            return up
        case .right:
            return right
        case .down:
            return down
        case .left:
            return left
        }
    }
}

private struct Maze {
    let rows: Int
    let cols: Int
    let start: GridPoint
    let goal: GridPoint

    private var cells: [[CellWalls]]

    init(rows: Int, cols: Int) {
        self.rows = rows
        self.cols = cols
        self.start = GridPoint(row: 0, col: 0)
        self.goal = GridPoint(row: rows - 1, col: cols - 1)
        self.cells = Array(
            repeating: Array(repeating: CellWalls(), count: cols),
            count: rows
        )

        generateMaze()
    }

    func hasWall(at point: GridPoint, direction: Direction) -> Bool {
        guard isInside(point) else { return true }
        return cells[point.row][point.col].contains(direction)
    }

    func canMove(from point: GridPoint, in direction: Direction) -> Bool {
        guard isInside(point) else { return false }
        guard !hasWall(at: point, direction: direction) else { return false }

        let destination = point.moved(in: direction)
        return isInside(destination)
    }

    private func isInside(_ point: GridPoint) -> Bool {
        point.row >= 0 && point.row < rows && point.col >= 0 && point.col < cols
    }

    private mutating func generateMaze() {
        var visited = Array(repeating: Array(repeating: false, count: cols), count: rows)
        var stack: [GridPoint] = [start]
        visited[start.row][start.col] = true

        while let current = stack.last {
            var unvisitedNeighbors: [(Direction, GridPoint)] = []

            for direction in Direction.allCases {
                let neighbor = current.moved(in: direction)
                guard isInside(neighbor) else { continue }
                guard !visited[neighbor.row][neighbor.col] else { continue }
                unvisitedNeighbors.append((direction, neighbor))
            }

            if let next = unvisitedNeighbors.randomElement() {
                removeWall(between: current, and: next.1, direction: next.0)
                visited[next.1.row][next.1.col] = true
                stack.append(next.1)
            } else {
                _ = stack.popLast()
            }
        }
    }

    private mutating func removeWall(between current: GridPoint, and neighbor: GridPoint, direction: Direction) {
        cells[current.row][current.col].remove(direction)
        cells[neighbor.row][neighbor.col].remove(direction.opposite)
    }
}

#Preview {
    ContentView()
}
