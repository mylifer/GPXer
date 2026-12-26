import Foundation
import Testing
@testable import TrackerCore

struct DiagnosisTests {
    @Test func exitReasons() {
        let j = #"{"applicationExitMetrics":{"backgroundExitData":{"cumulativeMemoryPressureExitCount":4,"cumulativeNormalAppExitCount":0,"cumulativeMemoryResourceLimitExitCount":1},"foregroundExitData":{"cumulativeNormalAppExitCount":0}},"memoryMetrics":{"peakMemoryUsage":"500 MB"}}"#
        #expect(Diagnosis.metrics(Data(j.utf8)) == "sistem: arkada kapanış: MemoryPressure 4, MemoryResourceLimit 1 · en çok bellek 500 MB")
        #expect(Diagnosis.metrics(Data("{}".utf8)) == nil)
        #expect(Diagnosis.metrics(Data("bozuk".utf8)) == nil)
    }

    @Test func heaviestPath() {
        let j = #"{"callStackPerThread":true,"callStacks":[{"threadAttributed":false,"callStackRootFrames":[{"binaryName":"X","offsetIntoBinaryTextSegment":1}]},{"threadAttributed":true,"callStackRootFrames":[{"binaryName":"MapKit","offsetIntoBinaryTextSegment":10,"sampleCount":2},{"binaryName":"SwiftUI","offsetIntoBinaryTextSegment":20,"sampleCount":9,"subFrames":[{"binaryName":"Uygulama","offsetIntoBinaryTextSegment":30,"sampleCount":9}]}]}]}"#
        let s = Diagnosis.stack(Data(j.utf8), app: "Uygulama")
        #expect(s == "SwiftUI+20 Uygulama+30 SwiftUI+20 Uygulama+30 | Uygulama+30")
        #expect(Diagnosis.stack(Data("{}".utf8), app: "Uygulama") == nil)
    }
}
