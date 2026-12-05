"""Replace `callback!(callbacks, :name).(args)` with the direct call named in default_callbacks, then drop the list."""
import re,sys
p=sys.argv[1]; s=open(p).read()
i=s.index("  defp default_callbacks do")
tbl=dict(re.findall(r"(\w+\??):\s*&([\w.]+)/\d+",s[i:]))
for name,fn in tbl.items():
    s=s.replace("callback!(callbacks, :%s).("%name,fn+"(")
s=re.sub(r"\b(source|replay_source)\(\s*callbacks,\s*",r"\1(",s)
s=s.replace("  defp callback!(callbacks, key), do: Keyword.fetch!(callbacks, key)\n\n","")
i=s.index("  defp default_callbacks do"); s=s[:i].rstrip()+"\nend\n"
# collapse build/6 -> build/7
a=s.index("  def build(\n"); b=s.index("  def build(\n",a+5)
s=s[:a]+s[b:]
s=s.replace("        operational_feedback,\n        callbacks\n      ) do","        operational_feedback\n      ) do")
s=s.replace("defp source(source, feedback, extra \\\\ %{}) do\n    OperationalFeedbackSourceMetadata.source(source, feedback, extra)\n  end","defp source(source, feedback, extra \\\\ %{}),\n    do: OperationalFeedbackSourceMetadata.source(source, feedback, extra)")
open(p,"w").write(s)
