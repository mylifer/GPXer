import Testing
@testable import TrackerCore

/// Uydurma ilçeler: boylama göre yan yana üç şerit.
private func strip(_ lat: Double, _ lon: Double) -> String? {
    lon < 30 ? "Batı, A" : lon < 31 ? "Orta, A" : lon < 32 ? "Doğu, B" : nil
}

struct TripNameTests {
    @Test func oneWay() {
        #expect(TripName.stops([[40, 29.5, 40, 30.5], [40, 30.6, 40, 31.5]], name: strip) == ["Batı, A", "Doğu, B"])
    }

    @Test func roundTripNamesTheFarthest() {
        #expect(TripName.stops([[40, 29.5, 40, 31.5, 40, 30.5, 40, 29.501]], name: strip) == ["Batı, A", "Doğu, B", "Batı, A"])
        // Aynı ilçenin başka yerine dönülse de.
        #expect(TripName.stops([[40, 29.5, 40, 30.5, 40, 29.8]], name: strip) == ["Batı, A", "Orta, A", "Batı, A"])
    }

    @Test func stayingInside() {
        #expect(TripName.stops([[40, 29.5, 40, 29.6]], name: strip) == ["Batı, A"])
        // Sınırda birkaç adım yolculuk değildir.
        #expect(TripName.stops([[40, 29.9995, 40, 30.0005]], name: strip) == ["Batı, A"])
    }

    @Test func unknownPlaces() {
        #expect(TripName.stops([[40, 29.5, 40, 33]], name: strip) == [])
        #expect(TripName.stops([[40, 33, 40, 29.5]], name: strip) == [])
        #expect(TripName.stops([[], [40]], name: strip) == [])
        #expect(TripName.stops([], name: strip) == [])
        // En uzak yerin adı bilinmiyorsa uydurulmaz.
        #expect(TripName.stops([[40, 29.5, 40, 33, 40, 29.5]], name: strip) == ["Batı, A"])
    }

    @Test func namesFromFilesAreNotGiven() {
        for s in ["WayLog-GPX-20250102120000", "2 Oca 2025 14:00:00", "GPXer-2026-01-02", "Track 001", "", "WayLog-GPX", "2025-01-02"] { #expect(!TripName.given(s), "\(s)") }
        for s in ["Kapadokya gezisi", "Yaz tatili 2022", "Kaçkarlar 2. gün"] { #expect(TripName.given(s), "\(s)") }
    }
}
