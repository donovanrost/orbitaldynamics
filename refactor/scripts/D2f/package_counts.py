"""D2f: replace the hand-written review_type counts of OperatorReview.PackageBuilder by a table."""
import re
p = "../../../packages/orbital_dynamics/lib/orbital_dynamics/operator_review/package_builder.ex"
src = open(p).read()
pat = re.compile(r'      "(\w+)" =>\s+Enum\.count\(rows, &\(&1\["review_type"\] == "(\w+)"\)\),\n')
pairs = pat.findall(src)
src = pat.sub("", src)
table = "  # Counter field => review type of the rows it counts.\n  @type_counts [\n" + ",\n".join(
    '    {"%s", "%s"}' % p for p in pairs) + "\n  ]\n\n"
src = src.replace("  def build(\n", table + "  def build(\n", 1)
src = src.replace('      "review_count" => length(rows),\n',
                  '      "review_count" => length(rows),\n', 1)
src = src.replace('      "review_type_counts" =>', '      "__TYPE_COUNTS__" => nil,\n      "review_type_counts" =>', 1)
open(p, "w").write(src)
print(len(pairs))
