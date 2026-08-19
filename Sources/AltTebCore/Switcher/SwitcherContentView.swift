import AppKit

/// 셀들을 그리드로 배치하는 컨테이너.
///
/// 좌표를 좌상단 원점으로 뒤집어 SwitcherLayout의 계산과 일치시킨다.
final class SwitcherContentView: NSView {
    private var cells: [WindowCellView] = []
    private var indexByIdentity: [WindowInfo.Identity: Int] = [:]
    private var selectedIndex = 0

    var onHoverIndex: ((Int) -> Void)?
    var onClickIndex: ((Int) -> Void)?

    /// 스위처가 뜬 자리에 마우스가 우연히 있으면 트래킹 영역 진입이 곧바로 발생한다.
    /// 그대로 두면 키보드로 고른 선택이 마우스 위치로 튄다. 마우스가 실제로 움직인 뒤부터 반응한다.
    private var hoverAnchor: CGPoint?

    override var isFlipped: Bool { true }

    func present(
        windows: [WindowInfo],
        selectedIndex: Int,
        layout: SwitcherLayout,
        style: AppearanceStyle,
        metrics: AppearanceMetrics,
        thumbnail: (WindowInfo) -> CGImage?
    ) {
        resizeCellPool(to: windows.count)
        indexByIdentity.removeAll(keepingCapacity: true)
        hoverAnchor = NSEvent.mouseLocation

        for (index, window) in windows.enumerated() {
            let cell = cells[index]
            cell.frame = layout.frame(at: index)
            cell.configure(
                with: window,
                thumbnail: thumbnail(window),
                style: style,
                metrics: metrics,
                thumbnailHeight: layout.thumbnailHeight
            )
            // 셀은 재사용되므로 인덱스가 바뀔 때마다 콜백을 다시 묶는다.
            cell.onHover = { [weak self] in self?.handleHover(at: index) }
            cell.onClick = { [weak self] in self?.onClickIndex?(index) }

            indexByIdentity[window.id] = index
        }

        self.selectedIndex = selectedIndex
        applySelection()
    }

    func updateSelection(_ index: Int) {
        selectedIndex = index
        applySelection()
    }

    /// 캡처가 끝난 썸네일이 뒤늦게 도착했을 때 해당 셀만 갱신한다.
    func updateThumbnail(for identity: WindowInfo.Identity, image: CGImage?) {
        guard let index = indexByIdentity[identity], cells.indices.contains(index) else { return }
        cells[index].updateThumbnail(image)
    }

    private func handleHover(at index: Int) {
        if let anchor = hoverAnchor {
            guard NSEvent.mouseLocation != anchor else { return }
            hoverAnchor = nil
        }
        onHoverIndex?(index)
    }

    /// 스위처는 연속으로 열리므로 셀을 매번 새로 만들지 않고 재사용한다.
    private func resizeCellPool(to count: Int) {
        while cells.count < count {
            let cell = WindowCellView()
            addSubview(cell)
            cells.append(cell)
        }
        while cells.count > count {
            cells.removeLast().removeFromSuperview()
        }
    }

    private func applySelection() {
        for (index, cell) in cells.enumerated() {
            cell.isSelected = (index == selectedIndex)
        }
    }
}
