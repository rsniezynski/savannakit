//
//  InnerTextView.swift
//  SavannaKit
//
//  Created by Louis D'hauwe on 09/07/2017.
//  Copyright © 2017 Silver Fox. All rights reserved.
//

import Foundation
import CoreGraphics
import AppKit
import Carbon.HIToolbox

protocol InnerTextViewDelegate: class {
	func didUpdateCursorFloatingState()
}

final class InnerTextView: NSTextView {

	weak var innerDelegate: InnerTextViewDelegate?
	
	var theme: SyntaxColorTheme?
	
	var cachedParagraphs: [Paragraph]?
    
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        
        let bannedItems = [
            "changeLayoutOrientation:",
            "replaceQuotesInSelection:",
            "toggleAutomaticQuoteSubstitution:",
            "orderFrontFontPanel:"
        ]
        
        // This is a mess.
        menu?.items = menu?.items.filter { menuItem in
            return !(menuItem.submenu?.items.contains { item in
                    return bannedItems.contains(item.action?.description ?? "")
                } ?? false)
        } ?? []
        
        return menu
    }
    
	func invalidateCachedParagraphs() {
		cachedParagraphs = nil
	}
    
    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        NotificationCenter.default.addObserver(self, selector: #selector(trackAutoClosedLocations(_:)), name: NSTextStorage.didProcessEditingNotification, object: textStorage)
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        NotificationCenter.default.addObserver(self, selector: #selector(trackAutoClosedLocations(_:)), name: NSTextStorage.didProcessEditingNotification, object: textStorage)
    }
    
    // Automatic closing
    
    private static let closingCharacters: Set<String> = [")", "]", "}", "\"", "'"]
    
    // Locations of closing characters inserted by auto-closing. Only these are
    // typed over, so a closing character the user typed earlier is never skipped.
    private var autoClosedLocations = IndexSet()
    
    @objc private func trackAutoClosedLocations(_ notification: Notification) {
        guard let textStorage = textStorage, textStorage.editedMask.contains(.editedCharacters) else {
            return
        }
        
        let edited = textStorage.editedRange
        let delta = textStorage.changeInLength
        let replacedEnd = edited.upperBound - delta
        
        var shifted = IndexSet()
        for location in autoClosedLocations {
            if location < edited.location {
                shifted.insert(location)
            } else if location >= replacedEnd {
                shifted.insert(location + delta)
            }
        }
        autoClosedLocations = shifted
    }
    
    private func textCharacter(at location: Int) -> String? {
        let string = self.string as NSString
        guard location >= 0, location < string.length else {
            return nil
        }
        return string.substring(with: NSRange(location: location, length: 1))
    }
    
    override func insertBacktab(_ sender: Any?) {
        // TODO: Handle this
    }
    
    
    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let typed = string as? String, typeOver(typed) {
            return
        }
        
        switch string as? String {
           case "[":
               insertAfter(string, "]")
           case "{":
               insertAfter(string, "}")
           case "(":
               insertAfter(string, ")")
           case "\"":
               insertQuotes(string, "\"")
           case "'":
               insertQuotes(string, "'")
           default:
               super.insertText(string, replacementRange: replacementRange)
           }
    }
    
    private func typeOver(_ typed: String) -> Bool {
        let selection = selectedRange()
        
        guard InnerTextView.closingCharacters.contains(typed),
              selectedRanges.count == 1,
              selection.length == 0,
              autoClosedLocations.contains(selection.location),
              textCharacter(at: selection.location) == typed else {
            return false
        }
        
        autoClosedLocations.remove(selection.location)
        setSelectedRange(NSRange(location: selection.location + 1, length: 0))
        scrollRangeToVisible(selectedRange())
        return true
    }
    
    private func insertAfter(_ before: Any, _ after: String) {
        
        // A quote typed right before an existing one most likely closes a string.
        let skipAfter = (before as? String) == after && textCharacter(at: selectedRange().upperBound) == after
        
        super.insertText(before, replacementRange: self.selectedRange)
        
        guard !skipAfter else {
            return
        }
        
        let closingLocation = selectedRange().location
        super.insertText(after, replacementRange: self.selectedRange)
        autoClosedLocations.insert(closingLocation)
        self.moveBackward(self)
    }
    
    private func insertQuotes(_ before: Any, _ after: String) {
        
        guard self.selectedRange.length > 0 else {
            insertAfter(before, after)
            return
        }
        
        var originalRange = self.selectedRange
        var targetRange = originalRange
        targetRange.length = 0
        
        super.insertText(before, replacementRange: targetRange)
        
        targetRange.location = originalRange.upperBound + 1
        
        super.insertText(after, replacementRange: targetRange)
        
        originalRange.location += 1
        
        self.setSelectedRange(originalRange)
    }
	
    override func insertTab(_ sender: Any?) {
        
        self.undoManager?.beginUndoGrouping()
        
        var range = self.selectedRange
        
        let spaces = String(repeating: " ", count: theme?.tabWidth ?? 4)
        
        super.insertText(spaces, replacementRange: range)
        
        self.undoManager?.endUndoGrouping()
        
        // TODO: Add selection tabbing support
    }
    
    // Overscroll
    // Inspired by https://christiantietze.de
    
    public func scrollViewDidResize(_ scrollView: NSScrollView) {
        let offset = scrollView.bounds.height / 4
        textContainerInset = NSSize(width: 0, height: offset)
        overscrollY = offset
    }

    var overscrollY: CGFloat = 0

    override var textContainerOrigin: NSPoint {
        return super
            .textContainerOrigin
            .applying(.init(translationX: 0, y: -overscrollY))
    }
    
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        return [.string]
    }
}
