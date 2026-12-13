import Testing

// Card #193: the day's list and the timeline show a planned block's note
// through `shownNote`, so a note stored with line breaks or surrounding
// spaces shows as one line in both, and a blank one shows as none, with no
// ", " left after the project.

@Test(arguments: [
    ("Review the checkout PR", "Review the checkout PR"),
    ("  Review the\ncheckout PR ", "Review the checkout PR"),
    ("\nReview the\r\n\ncheckout PR\n", "Review the checkout PR"),
    ("   ", nil),
    (" \n\t\n ", nil),
    ("", nil),
] as [(String, String?)])
func `a shown note is one trimmed line, and a blank note shows as none`(note: String, shown: String?) {
    #expect(note.shownNote == shown)
}
