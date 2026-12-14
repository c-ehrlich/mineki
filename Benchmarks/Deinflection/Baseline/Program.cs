using System.Text.Json;
using Jiten.Parser;

var engine = Deconjugator.Instance;
var terms = File.ReadAllLines(args[0]);
if (args[1] == "--time")
{
    var batches = terms.Select((term, i) => (term, i))
        .GroupBy(x => x.i % 9).Select(g => g.Select(x => x.term).ToArray()).ToArray();
    foreach (var batch in batches.Concat(Enumerable.Repeat(terms, 7)))
    {
        int count = 0;
        var start = System.Diagnostics.Stopwatch.GetTimestamp();
        foreach (var term in batch) count += engine.Deconjugate(term).Count();
        var elapsed = System.Diagnostics.Stopwatch.GetElapsedTime(start);
        Console.WriteLine($"{elapsed.Ticks * 100} {count} {batch.Length}");
    }
    return;
}
var forms = terms.ToDictionary(
    term => term,
    term => engine.Deconjugate(term).Select(form => new[] { form.Text, form.Tags.LastOrDefault() })
);
File.WriteAllText(args[1], JsonSerializer.Serialize(forms));

namespace Jiten.Parser.Diagnostics
{
    public static class ParserCounters
    {
        public static bool SectionTiming => false;
    }
}
