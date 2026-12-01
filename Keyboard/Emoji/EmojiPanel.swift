import TypingModel
import UIKit

/// The emoji keyboard: a search pill, the catalog in pages that scroll sideways, and a bar of
/// categories. Emoji are drawn as cached bitmaps (`EmojiGlyphRenderer`), not text, so paging
/// through the catalog stays inside the keyboard's memory limit.
@MainActor
final class EmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onEmoji: ((String) -> Void)?
    var onDelete: (() -> Void)?
    /// Back to the letters.
    var onClose: (() -> Void)?
    /// The search pill was tapped: the keyboard shows its keys and types into the search.
    var onSearch: (() -> Void)?

    private let index: EmojiIndex
    private let renderer = EmojiGlyphRenderer()
    private let recents: EmojiRecents
    /// The catalog by category, with recent emoji as the first section.
    private var sections: [(title: String, symbol: String, emoji: [String])] = []
    private let grid: UICollectionView
    private let categoryBar = UIStackView()
    private var categoryButtons: [UIButton] = []
    private let searchPill = UIButton(type: .system)
    private let sectionTitle = UILabel()

    static let cell: CGFloat = 40

    init(index: EmojiIndex, recents: EmojiRecents) {
        self.index = index
        self.recents = recents
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: Self.cell, height: Self.cell)
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 14)
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        buildSections()
        buildLayout()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func buildSections() {
        var byCategory: [EmojiIndex.Category: [String]] = [:]
        for item in index.all { byCategory[item.category, default: []].append(item.emoji) }
        sections = [("Frequently used", "clock", recents.list)]
        for category in EmojiIndex.Category.allCases {
            sections.append((category.title, category.symbol, byCategory[category] ?? []))
        }
    }

    /// Re-reads the recent emoji, for when the panel opens again.
    func refresh() {
        sections[0].emoji = recents.list
        grid.reloadSections(IndexSet(integer: 0))
    }

    private func buildLayout() {
        backgroundColor = .clear

        var pill = UIButton.Configuration.filled()
        pill.baseBackgroundColor = UIColor.label.withAlphaComponent(0.1)
        pill.baseForegroundColor = .secondaryLabel
        pill.cornerStyle = .capsule
        pill.image = UIImage(systemName: "magnifyingglass")
        pill.imagePadding = 6
        pill.title = "Search Emoji"
        pill.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)
        searchPill.configuration = pill
        searchPill.contentHorizontalAlignment = .leading
        searchPill.addAction(UIAction { [weak self] _ in self?.onSearch?() }, for: .touchUpInside)

        sectionTitle.font = .systemFont(ofSize: 12, weight: .semibold)
        sectionTitle.textColor = .secondaryLabel
        sectionTitle.text = sections.first(where: { !$0.emoji.isEmpty })?.title.uppercased()

        grid.backgroundColor = .clear
        grid.dataSource = self
        grid.delegate = self
        grid.showsHorizontalScrollIndicator = false
        grid.register(GlyphCell.self, forCellWithReuseIdentifier: "glyph")

        categoryBar.axis = .horizontal
        categoryBar.distribution = .fillEqually
        let abc = UIButton(type: .system)
        abc.setTitle("ABC", for: .normal)
        abc.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        abc.tintColor = .label
        abc.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        categoryBar.addArrangedSubview(abc)
        for (position, section) in sections.enumerated() {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: section.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14)), for: .normal)
            button.tintColor = .secondaryLabel
            button.accessibilityLabel = section.title
            button.addAction(UIAction { [weak self] _ in self?.jump(to: position) }, for: .touchUpInside)
            categoryButtons.append(button)
            categoryBar.addArrangedSubview(button)
        }
        let delete = UIButton(type: .system)
        delete.setImage(UIImage(systemName: "delete.left"), for: .normal)
        delete.tintColor = .label
        delete.accessibilityLabel = "Delete"
        delete.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        categoryBar.addArrangedSubview(delete)

        for view in [searchPill, sectionTitle, grid, categoryBar] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            searchPill.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            searchPill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            searchPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            searchPill.heightAnchor.constraint(equalToConstant: 32),
            sectionTitle.topAnchor.constraint(equalTo: searchPill.bottomAnchor, constant: 6),
            sectionTitle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            grid.topAnchor.constraint(equalTo: sectionTitle.bottomAnchor, constant: 2),
            grid.leadingAnchor.constraint(equalTo: leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor),
            grid.heightAnchor.constraint(equalToConstant: 3 * Self.cell),
            categoryBar.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 2),
            categoryBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            categoryBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            categoryBar.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            categoryBar.heightAnchor.constraint(equalToConstant: 30),
        ])
        highlight(sections[0].emoji.isEmpty ? 1 : 0)
    }

    private func jump(to section: Int) {
        guard !sections[section].emoji.isEmpty else { return }
        grid.scrollToItem(at: IndexPath(item: 0, section: section), at: .left, animated: false)
        highlight(section)
    }

    private func highlight(_ section: Int) {
        for (position, button) in categoryButtons.enumerated() {
            button.tintColor = position == section ? .label : .secondaryLabel
        }
        sectionTitle.text = sections[section].title.uppercased()
    }

    // MARK: Grid

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emoji.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "glyph", for: indexPath) as! GlyphCell
        let emoji = sections[indexPath.section].emoji[indexPath.item]
        cell.show(renderer.glyph(for: emoji, size: 30, scale: traitCollection.displayScale), emoji: emoji)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let emoji = sections[indexPath.section].emoji[indexPath.item]
        recents.use(emoji)
        UIDevice.current.playInputClick()
        onEmoji?(emoji)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let probe = CGPoint(x: scrollView.contentOffset.x + 20, y: Self.cell / 2)
        if let path = grid.indexPathForItem(at: probe) { highlight(path.section) }
    }

    /// The panel's glyphs go when it does.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { renderer.purge() }
    }

    private final class GlyphCell: UICollectionViewCell {
        private let image = UIImageView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            image.contentMode = .center
            image.frame = contentView.bounds
            image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(image)
            isAccessibilityElement = true
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        func show(_ glyph: EmojiGlyph?, emoji: String) {
            image.image = glyph.map { UIImage(cgImage: $0.image, scale: traitCollection.displayScale, orientation: .up) }
            accessibilityLabel = emoji
        }
    }
}

/// The emoji you used last, newest first, kept in the shared folder's defaults.
@MainActor
final class EmojiRecents {
    private let defaults: UserDefaults?
    private static let key = "keyboard.recentEmoji"
    static let limit = 30

    init(defaults: UserDefaults?) {
        self.defaults = defaults
    }

    var list: [String] { defaults?.stringArray(forKey: Self.key) ?? [] }

    func use(_ emoji: String) {
        var list = self.list.filter { $0 != emoji }
        list.insert(emoji, at: 0)
        defaults?.set(Array(list.prefix(Self.limit)), forKey: Self.key)
    }
}

/// While searching emoji the keys type into this, shown in the bar above the keys with the
/// matches beside it.
@MainActor
final class EmojiSearchBar: UIView {
    var onEmoji: ((String) -> Void)?
    var onDone: (() -> Void)?
    private(set) var query = ""
    private let field = UILabel()
    private let results = UIStackView()
    private let index: EmojiIndex
    private let recents: EmojiRecents

    init(index: EmojiIndex, recents: EmojiRecents) {
        self.index = index
        self.recents = recents
        super.init(frame: .zero)
        let done = UIButton(type: .system)
        done.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        done.tintColor = .secondaryLabel
        done.accessibilityLabel = "End emoji search"
        done.addAction(UIAction { [weak self] _ in self?.onDone?() }, for: .touchUpInside)
        field.font = .systemFont(ofSize: 15)
        field.textColor = .label
        field.setContentHuggingPriority(.required, for: .horizontal)
        // A plain row, not a scroll view: iOS 26 blurs a short scroll view's edges over its content.
        results.axis = .horizontal
        results.spacing = 2
        results.alignment = .center
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [done, field, results, spacer])
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            results.heightAnchor.constraint(equalToConstant: 40),
        ])
        update("")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(_ query: String) {
        self.query = query
        field.text = query.isEmpty ? "Search Emoji" : query
        field.textColor = query.isEmpty ? .secondaryLabel : .label
        results.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // As many as fit beside the query on a phone.
        let found = Array((query.isEmpty ? recents.list : index.search(query, recent: recents.list, limit: 7)).prefix(7))
        for emoji in found {
            // A custom button: a system one tints its title, which smears colour emoji.
            let button = UIButton(type: .custom)
            button.setTitle(emoji, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 28)
            button.accessibilityLabel = emoji
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            button.addAction(UIAction { [weak self] _ in
                self?.recents.use(emoji)
                self?.onEmoji?(emoji)
            }, for: .touchUpInside)
            results.addArrangedSubview(button)
        }
    }
}
