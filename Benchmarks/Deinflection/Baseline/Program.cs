using System.Text.Json;
using Jiten.Parser;

var engine = Deconjugator.Instance;
var forms = File.ReadLines(args[0]).ToDictionary(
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
