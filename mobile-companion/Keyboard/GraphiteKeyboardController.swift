import UIKit
import CoreText

/// Isolated custom keyboard: only direct user key presses call the three text
/// input operations below. No document context, selection, clipboard or storage.
final class GraphiteKeyboardController:UIInputViewController {
    private var layout=GKLayout()
    private let grid=UIStackView()
    private var height:NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        if UIFont(name:"GraphitePixelDisplay-Regular",size:17)==nil,
           let url=Bundle.main.url(forResource:"GraphitePixelDisplay-Regular",withExtension:"ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
        }
        view.backgroundColor=UIColor(white:0.09,alpha:1)
        grid.axis = .vertical
        grid.distribution = .fillEqually
        grid.spacing=5
        grid.translatesAutoresizingMaskIntoConstraints=false
        view.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo:view.topAnchor,constant:6),
            grid.bottomAnchor.constraint(equalTo:view.bottomAnchor,constant:-6),
            grid.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:4),
            grid.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-4)
        ])
        height=view.heightAnchor.constraint(equalToConstant:222)
        height?.priority = .defaultHigh
        height?.isActive=true
        rebuild()
    }
    private func rebuild(){
        for old in grid.arrangedSubviews {grid.removeArrangedSubview(old);old.removeFromSuperview()}
        for keys in layout.rows {
            let row=UIStackView()
            row.axis = .horizontal;row.distribution = .fill
            row.spacing=3
            for key in keys {
                let b=UIButton(type:.system)
                b.setTitle(layout.title(key),for:.normal)
                b.setTitleColor(.white,for:.normal)
                b.titleLabel?.font = key.isCharacter ? (UIFont(name:"GraphitePixelDisplay-Regular",size:17) ?? .monospacedSystemFont(ofSize:17,weight:.semibold)) : .monospacedSystemFont(ofSize:13,weight:.semibold)
                b.titleLabel?.adjustsFontSizeToFitWidth=true
                b.titleLabel?.minimumScaleFactor=0.55
                b.contentEdgeInsets=UIEdgeInsets(top:3,left:1,bottom:3,right:1)
                b.backgroundColor=UIColor(white:key.isCharacter ? 0.22:0.14,alpha:1)
                if key == .shift && layout.shift != .off {b.backgroundColor=UIColor(white:0.43,alpha:1)}
                b.layer.cornerRadius=4
                b.layer.borderWidth=1
                b.layer.borderColor=UIColor(white:0.40,alpha:1).cgColor
                b.accessibilityLabel=layout.label(key)
                b.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
                b.setContentHuggingPriority(.defaultLow,for:.horizontal)
                b.addAction(UIAction{[weak self] _ in self?.press(key)},for:.touchUpInside)
                row.addArrangedSubview(b)
            }
            if let first=row.arrangedSubviews.first {
                for (idx,item) in row.arrangedSubviews.enumerated() where idx>0 {
                    let key=keys[idx]
                    item.widthAnchor.constraint(equalTo:first.widthAnchor,multiplier:key == .space ? 2.7:1).isActive=true
                }
            }
            grid.addArrangedSubview(row)
        }
    }
    private func press(_ key:GKKey){
        switch layout.press(key) {
        case .insert(let text):textDocumentProxy.insertText(text)
        case .delete:textDocumentProxy.deleteBackward()
        case .nextKeyboard:advanceToNextInputMode()
        case .none:break
        }
        rebuild()
    }
}
