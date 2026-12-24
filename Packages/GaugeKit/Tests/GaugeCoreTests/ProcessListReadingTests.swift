import GaugeCore
import Testing

@Suite struct ProcessListReadingTests {
    @Test func thePictureAloneNeedsOneList() {
        var reading = ProcessListReading()
        #expect(!reading.isShown && reading.needsList)
        reading.openPreview()
        #expect(reading.isShown && reading.readsOnce && reading.needsList)
        reading.received()
        #expect(reading.holdsList && !reading.needsList)
        reading.readAgain()
        #expect(reading.needsList)
    }

    @Test func anOpenDropdownStaysLive() {
        var reading = ProcessListReading()
        reading.openPreview()
        reading.received()
        reading.openDetail()
        #expect(reading.isLive && !reading.readsOnce && reading.needsList)
        reading.received()
        #expect(!reading.holdsList && reading.needsList)
        let wasLastDropdown = reading.closeDetail()
        #expect(wasLastDropdown)
        // The picture reads one list again, and keeps it.
        #expect(reading.readsOnce && reading.needsList)
        let wasLastPicture = reading.closePreview()
        #expect(wasLastPicture)
        #expect(!reading.isShown)
    }
}
