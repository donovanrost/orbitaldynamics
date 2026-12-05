import sys,re
def bridge(path, call):
    s=open(path).read().rstrip()
    assert s.endswith('end')
    s=s[:-3].rstrip()+"""

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path), do: %s
end
""" % call
    open(path,'w').write(s)
if __name__=='__main__':
    bridge(sys.argv[1], sys.argv[2])
