extension Array {
    /// 범위를 벗어나면 nil을 돌려주는 인덱스 접근.
    ///
    /// 스위처가 열려 있는 동안에도 창은 닫힐 수 있어, 선택 인덱스가 목록보다 커지는 순간이 있다.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
