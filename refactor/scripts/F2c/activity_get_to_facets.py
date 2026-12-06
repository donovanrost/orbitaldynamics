import re,sys
# rewrite Activity.get(x, :flat) in activity_test.exs and facets_test.exs to facet access
sys.path.insert(0,'.')
import json
p='packages/orbital_dynamics/test/orbital_dynamics/activity_test.exs'
loc={ # flat -> facet.canonical (derived from facets.ex, collapsed synonyms)
'attitude_mode':'thermal_pointing.pointing_mode','attitude_target_id':'thermal_pointing.pointing_target_id',
'attitude_error_deg':'thermal_pointing.pointing_error_deg','attitude_status':'thermal_pointing.pointing_status',
'attitude_confidence':'thermal_pointing.pointing_confidence',
'roll_deg':'thermal_pointing.roll_deg','pitch_deg':'thermal_pointing.pitch_deg','yaw_deg':'thermal_pointing.yaw_deg',
'data_rate_mb_s':'link.data_rate_mb_s','downlink_rate_mb_s':'link.data_rate_mb_s',
'actual_data_rate_mb_s':'link.actual_data_rate_mb_s','actual_duration_s':'link.actual_duration_s',
'data_rate_mbps':'link.data_rate_mbps','downlink_rate_mbps':'link.data_rate_mbps',
'command_window_id':'contact.command_window_id','command_window_type':'contact.command_window_type',
'battery_energy_generated_wh':'resource.battery_energy_generated_wh'}
s=open(p).read()
s=re.sub(r'Activity\.get\((\w+), :(\w+)\)',lambda m:f'{m[1]}.{loc[m[2]]}',s)
open(p,'w').write(s)
