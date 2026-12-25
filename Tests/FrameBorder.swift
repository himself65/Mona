/// Pixel indices along the four sides of a square animation frame.
func frameBorder(side: Int) -> [Int] {
    let last = side * side - 1
    var indices: [Int] = []
    for offset in 0..<side {
        let row = offset * side
        indices.append(offset)
        indices.append(last - offset)
        indices.append(row)
        indices.append(row + side - 1)
    }
    return indices
}
