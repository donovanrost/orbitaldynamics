use super::{cos, sin};
pub struct Context {
    pub day: f64,
    pub sec: f64,
    pub lat: f64,
    pub long: f64,
    pub tloc: f64,
    pub df: f64,
    pub dfa: f64,
    pub ap: [f64; 7],
    pub l10: f64,
    pub l20: f64,
    pub l30: f64,
    pub l40: f64,
    pub l50: f64,
    pub l60: f64,
    pub l11: f64,
    pub l21: f64,
    pub l31: f64,
    pub l41: f64,
    pub l51: f64,
    pub l61: f64,
    pub l22: f64,
    pub l32: f64,
    pub l42: f64,
    pub l52: f64,
    pub l72: f64,
    pub l33: f64,
    pub l43: f64,
    pub l63: f64,
    pub stloc: f64,
    pub ctloc: f64,
    pub s2tloc: f64,
    pub c2tloc: f64,
    pub s3tloc: f64,
    pub c3tloc: f64,
    pub storm: bool,
}
pub fn prepare(
    day: f64,
    sec: f64,
    lat: f64,
    long: f64,
    tloc: f64,
    f107a: f64,
    f107: f64,
    ap: [f64; 7],
    storm: bool,
) -> Context {
    let c = sin(lat * 0.0174533);
    let s = cos(lat * 0.0174533);
    let c2 = c * c;
    let c4 = c2 * c2;
    let s2 = s * s;
    let l10 = c;
    let l20 = 0.5 * (3.0 * c2 - 1.0);
    let l30 = 0.5 * (5.0 * c * c2 - 3.0 * c);
    let l40 = (35.0 * c4 - 30.0 * c2 + 3.0) / 8.0;
    let l50 = (63.0 * c2 * c2 * c - 70.0 * c2 * c + 15.0 * c) / 8.0;
    let l60 = (11.0 * c * l50 - 5.0 * l40) / 6.0;
    let l11 = s;
    let l21 = 3.0 * c * s;
    let l31 = 1.5 * (5.0 * c2 - 1.0) * s;
    let l41 = 2.5 * (7.0 * c2 * c - 3.0 * c) * s;
    let l51 = 1.875 * (21.0 * c4 - 14.0 * c2 + 1.0) * s;
    let l61 = (11.0 * c * l51 - 6.0 * l41) / 5.0;
    let l22 = 3.0 * s2;
    let l32 = 15.0 * s2 * c;
    let l42 = 7.5 * (7.0 * c2 - 1.0) * s2;
    let l52 = 3.0 * c * l42 - 2.0 * l32;
    let l62 = (11.0 * c * l52 - 7.0 * l42) / 4.0;
    let l72 = (13.0 * c * l62 - 8.0 * l52) / 5.0;
    let l33 = 15.0 * s2 * s;
    let l43 = 105.0 * s2 * s * c;
    let l53 = (9.0 * c * l43 - 7.0 * l33) / 2.0;
    let l63 = (11.0 * c * l53 - 8.0 * l43) / 3.0;
    Context {
        day,
        sec,
        lat,
        long,
        tloc,
        df: f107 - f107a,
        dfa: f107a - 150.0,
        ap,
        l10,
        l20,
        l30,
        l40,
        l50,
        l60,
        l11,
        l21,
        l31,
        l41,
        l51,
        l61,
        l22,
        l32,
        l42,
        l52,
        l72,
        l33,
        l43,
        l63,
        stloc: sin(1.0 * 0.2618 * tloc),
        ctloc: cos(1.0 * 0.2618 * tloc),
        s2tloc: sin(2.0 * 0.2618 * tloc),
        c2tloc: cos(2.0 * 0.2618 * tloc),
        s3tloc: sin(3.0 * 0.2618 * tloc),
        c3tloc: cos(3.0 * 0.2618 * tloc),
        storm,
    }
}
pub fn upper(ctx: &Context, p: &[f64], activity: f64) -> f64 {
    let l10 = ctx.l10;
    let l20 = ctx.l20;
    let l30 = ctx.l30;
    let l40 = ctx.l40;
    let l50 = ctx.l50;
    let l60 = ctx.l60;
    let l11 = ctx.l11;
    let l21 = ctx.l21;
    let l31 = ctx.l31;
    let l41 = ctx.l41;
    let l51 = ctx.l51;
    let l61 = ctx.l61;
    let l22 = ctx.l22;
    let l32 = ctx.l32;
    let l42 = ctx.l42;
    let l52 = ctx.l52;
    let l72 = ctx.l72;
    let l33 = ctx.l33;
    let l43 = ctx.l43;
    let l63 = ctx.l63;
    let day = ctx.day;
    let sec = ctx.sec;
    let long = ctx.long;
    let tloc = ctx.tloc;
    let df = ctx.df;
    let dfa = ctx.dfa;
    let stloc = ctx.stloc;
    let ctloc = ctx.ctloc;
    let s2tloc = ctx.s2tloc;
    let c2tloc = ctx.c2tloc;
    let s3tloc = ctx.s3tloc;
    let c3tloc = ctx.c3tloc;
    let cd14 = cos(1.0 * 0.0172142 * (day - p[13]));
    let cd18 = cos(2.0 * 0.0172142 * (day - p[17]));
    let cd32 = cos(1.0 * 0.0172142 * (day - p[31]));
    let cd39 = cos(2.0 * 0.0172142 * (day - p[38]));
    let flux =
        p[19] * df * (1.0 + p[59] * dfa) + p[20] * df * df + p[21] * dfa + p[29] * dfa.powf(2.0);
    let f1 = 1.0 + (p[47] * dfa + p[19] * df + p[20] * df * df);
    let f2 = 1.0 + (p[49] * dfa + p[19] * df + p[20] * df * df);
    let zonal = p[1] * l20 + p[2] * l40 + p[22] * l60 + p[14] * l20 * dfa + p[26] * l10;
    let annual = p[18] * cd32;
    let semiannual = (p[15] + p[16] * l20) * cd18;
    let asymmetric_annual = f1 * (p[9] * l10 + p[10] * l30) * cd14;
    let asymmetric_semiannual = p[37] * l10 * cd39;
    let t71 = p[11] * l21 * cd14;
    let t72 = p[12] * l21 * cd14;
    let diurnal = f2
        * ((p[3] * l11 + p[4] * l31 + p[27] * l51 + t71) * ctloc
            + (p[6] * l11 + p[7] * l31 + p[28] * l51 + t72) * stloc);
    let t81 = (p[23] * l32 + p[35] * l52) * cd14;
    let t82 = (p[33] * l32 + p[36] * l52) * cd14;
    let semidiurnal = f2
        * ((p[5] * l22 + p[41] * l42 + t81) * c2tloc + (p[8] * l22 + p[42] * l42 + t82) * s2tloc);
    let terdiurnal = f2
        * ((p[39] * l33 + (p[93] * l43 + p[46] * l63) * cd14) * s3tloc
            + (p[40] * l33 + (p[94] * l43 + p[48] * l63) * cd14) * c3tloc);
    let daily_magnetic = activity
        * (p[32]
            + p[45] * l20
            + p[34] * l40
            + (p[100] * l10 + p[101] * l30 + p[102] * l50) * cd14
            + (p[121] * l11 + p[122] * l31 + p[123] * l51) * cos(0.2618 * (tloc - p[124])));
    let storm_magnetic = activity
        * (p[50]
            + p[96] * l20
            + p[54] * l40
            + (p[125] * l10 + p[126] * l30 + p[127] * l50) * cd14
            + (p[128] * l11 + p[129] * l31 + p[130] * l51) * cos(0.2618 * (tloc - p[131])));
    let longitude = (1.0 + p[80] * dfa)
        * ((p[64] * l21
            + p[65] * l41
            + p[66] * l61
            + p[103] * l11
            + p[104] * l31
            + p[105] * l51
            + (p[109] * l11 + p[110] * l31 + p[111] * l51) * cd14)
            * cos(0.0174533 * long)
            + (p[90] * l21
                + p[91] * l41
                + p[92] * l61
                + p[106] * l11
                + p[107] * l31
                + p[108] * l51
                + (p[112] * l11 + p[113] * l31 + p[114] * l51) * cd14)
                * sin(0.0174533 * long));
    let universal_time = (1.0 + p[95] * l10)
        * (1.0 + p[81] * dfa)
        * (1.0 + p[119] * l10 * cd14)
        * ((p[68] * l10 + p[69] * l30 + p[70] * l50) * cos(7.2722e-5 * (sec - p[71])));
    let universal_time = universal_time
        + (p[76] * l32 + p[77] * l52 + p[78] * l72)
            * cos(7.2722e-5 * (sec - p[79]) + 2.0 * 0.0174533 * long)
            * (1.0 + p[137] * dfa);
    let daily_longitude = activity
        * (1.0 + p[120] * l10)
        * ((p[60] * l21 + p[61] * l41 + p[62] * l61) * cos(0.0174533 * (long - p[63])))
        + activity
            * (p[115] * l11 + p[116] * l31 + p[117] * l51)
            * cd14
            * cos(0.0174533 * (long - p[118]))
        + activity * (p[83] * l10 + p[84] * l30 + p[85] * l50) * cos(7.2722e-5 * (sec - p[75]));
    let storm_longitude = activity
        * (1.0 + p[132] * l10)
        * ((p[52] * l21 + p[98] * l41 + p[67] * l61) * cos(0.0174533 * (long - p[97])))
        + activity
            * (p[133] * l11 + p[134] * l31 + p[135] * l51)
            * cd14
            * cos(0.0174533 * (long - p[136]))
        + activity * (p[55] * l10 + p[56] * l30 + p[57] * l50) * cos(7.2722e-5 * (sec - p[58]));
    let magnetic = if ctx.storm {
        storm_magnetic
    } else {
        daily_magnetic
    };
    let magnetic_longitude = if ctx.storm {
        storm_longitude
    } else {
        daily_longitude
    };
    p[30]
        + flux
        + zonal
        + annual
        + semiannual
        + asymmetric_annual
        + asymmetric_semiannual
        + diurnal
        + semidiurnal
        + terdiurnal
        + magnetic
        + longitude
        + universal_time
        + magnetic_longitude
}
pub fn lower(ctx: &Context, p: &[f64], activity: f64) -> f64 {
    let l10 = ctx.l10;
    let l20 = ctx.l20;
    let l30 = ctx.l30;
    let l40 = ctx.l40;
    let l50 = ctx.l50;
    let l60 = ctx.l60;
    let l11 = ctx.l11;
    let l21 = ctx.l21;
    let l31 = ctx.l31;
    let l41 = ctx.l41;
    let l51 = ctx.l51;
    let l61 = ctx.l61;
    let l22 = ctx.l22;
    let l32 = ctx.l32;
    let l42 = ctx.l42;
    let l52 = ctx.l52;
    let l33 = ctx.l33;
    let day = ctx.day;
    let long = ctx.long;
    let dfa = ctx.dfa;
    let stloc = ctx.stloc;
    let ctloc = ctx.ctloc;
    let s2tloc = ctx.s2tloc;
    let c2tloc = ctx.c2tloc;
    let s3tloc = ctx.s3tloc;
    let c3tloc = ctx.c3tloc;
    let cd14 = cos(1.0 * 0.0172142 * (day - p[13]));
    let cd18 = cos(2.0 * 0.0172142 * (day - p[17]));
    let cd32 = cos(1.0 * 0.0172142 * (day - p[31]));
    let cd39 = cos(2.0 * 0.0172142 * (day - p[38]));
    let flux = p[21] * dfa;
    let zonal = p[1] * l20 + p[2] * l40 + p[22] * l60 + p[26] * l10 + p[14] * l30 + p[59] * l50;
    let annual = (p[18] + p[47] * l20 + p[29] * l40) * cd32;
    let semiannual = (p[15] + p[16] * l20 + p[30] * l40) * cd18;
    let asymmetric_annual = (p[9] * l10 + p[10] * l30 + p[20] * l50) * cd14;
    let asymmetric_semiannual = p[37] * l10 * cd39;
    let t71 = p[11] * l21 * cd14;
    let t72 = p[12] * l21 * cd14;
    let diurnal = (p[3] * l11 + p[4] * l31 + t71) * ctloc + (p[6] * l11 + p[7] * l31 + t72) * stloc;
    let t81 = (p[23] * l32 + p[35] * l52) * cd14;
    let t82 = (p[33] * l32 + p[36] * l52) * cd14;
    let semidiurnal =
        (p[5] * l22 + p[41] * l42 + t81) * c2tloc + (p[8] * l22 + p[42] * l42 + t82) * s2tloc;
    let terdiurnal = p[39] * l33 * s3tloc + p[40] * l33 * c3tloc;
    let daily_magnetic = activity * (p[32] + p[45] * l20);
    let storm_magnetic = p[50] * activity + p[96] * l20 * activity;
    let longitude = (1.0
        + l10
            * (p[80] * cos(0.0172142 * (day - p[81]))
                + p[85] * cos(2.0 * 0.0172142 * (day - p[86])))
        + p[83] * cos(0.0172142 * (day - p[84]))
        + p[87] * cos(2.0 * 0.0172142 * (day - p[88])))
        * ((p[64] * l21 + p[65] * l41 + p[66] * l61 + p[74] * l11 + p[75] * l31 + p[76] * l51)
            * cos(0.0174533 * long)
            + (p[90] * l21 + p[91] * l41 + p[92] * l61 + p[77] * l11 + p[78] * l31 + p[79] * l51)
                * sin(0.0174533 * long));
    let magnetic = if ctx.storm {
        storm_magnetic
    } else {
        daily_magnetic
    };
    flux + zonal
        + annual
        + semiannual
        + asymmetric_annual
        + asymmetric_semiannual
        + diurnal
        + semidiurnal
        + terdiurnal
        + magnetic
        + longitude
}

fn response(ap: f64, k: f64, amplitude: f64) -> f64 {
    let d = ap - 4.0;
    if k == 0.0 {
        d
    } else {
        d + (amplitude - 1.0) * (d + ((-k * d).exp() - 1.0) / k)
    }
}
pub fn activity(ctx: &Context, p: &[f64]) -> f64 {
    if !ctx.storm {
        return response(ctx.ap[0], if p[43] < 0.0 { 1.0e-5 } else { p[43] }, p[44]);
    }
    if p[51] == 0.0 {
        return 0.0;
    }
    let w =
        0.99999_f64.min((-10800.0 * p[51].abs() / (1.0 + p[138] * (45.0 - ctx.lat.abs()))).exp());
    let [_, a, b, c, d, e, f] = ctx.ap.map(|v| response(v, p[24].max(0.0001), p[25]));
    (a + b * w
        + c * w * w
        + d * w.powf(3.0)
        + (e * w.powf(4.0) + f * w.powf(12.0)) * (1.0 - w.powf(8.0)) / (1.0 - w))
        / (1.0 + w.sqrt() * (1.0 - w.powf(19.0)) / (1.0 - w))
}
