//! Numeric part of a single modulation and coding declaration.
//! The caller binds source, target metric and probability to its threshold.
#[derive(Clone, Copy, Debug)]
pub enum Threshold {
    EsN0(f64),
    EbN0 {
        db: f64,
        reference_bits_per_symbol: f64,
    },
}

#[derive(Clone, Copy, Debug)]
pub struct Transmission {
    pub threshold: Threshold,
    pub implementation_loss_db: f64,
    pub modulation_loss_db: f64,
    pub required_margin_db: f64,
    pub net_bits_per_symbol: f64,
    pub roll_off: f64,
    pub allocated_bandwidth_hz: f64,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Clock {
    pub closure_c_n0_db_hz: f64,
    pub symbol_rate_sps: f64,
    pub information_rate_bps: f64,
    pub occupied_bandwidth_hz: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransmissionError {
    AllocatedBandwidth,
    RequiredMargin,
    NetBitsPerSymbol,
    RollOff,
    ThresholdValue,
    ReferenceBitsPerSymbol,
    ImplementationLoss,
    ModulationLoss,
    SymbolRates,
    SymbolRate,
    DuplicateSymbolRate,
    InformationRate,
    NonfiniteArithmetic,
    NoRateFitsAllocation,
}

impl core::fmt::Display for TransmissionError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::AllocatedBandwidth => f.write_str("invalid allocated bandwidth"),
            Self::RequiredMargin => f.write_str("invalid required margin"),
            Self::NetBitsPerSymbol => f.write_str("invalid net bits per symbol"),
            Self::RollOff => f.write_str("invalid roll-off"),
            Self::ThresholdValue => f.write_str("invalid transmission threshold"),
            Self::ReferenceBitsPerSymbol => f.write_str("invalid reference bits per symbol"),
            Self::ImplementationLoss => f.write_str("invalid implementation loss"),
            Self::ModulationLoss => f.write_str("invalid modulation loss"),
            Self::SymbolRates => f.write_str("invalid symbol rates"),
            Self::SymbolRate => f.write_str("invalid symbol rate"),
            Self::DuplicateSymbolRate => f.write_str("duplicate symbol rate"),
            Self::InformationRate => f.write_str("invalid information rate"),
            Self::NonfiniteArithmetic => f.write_str("non-finite transmission arithmetic"),
            Self::NoRateFitsAllocation => f.write_str("no rate fits the allocation"),
        }
    }
}

impl core::error::Error for TransmissionError {}

pub(crate) fn positive(x: f64) -> bool {
    x > 0. && x.is_finite()
}

impl Transmission {
    /// Sort clocks slowest first. Duplicate rates are invalid even outside the allocation.
    pub fn prepare(self, symbol_rates_sps: &[f64]) -> Result<Vec<Clock>, TransmissionError> {
        use TransmissionError::*;
        if !positive(self.allocated_bandwidth_hz) {
            return Err(AllocatedBandwidth);
        }
        if !(0. ..=100.).contains(&self.required_margin_db) {
            return Err(RequiredMargin);
        }
        if !positive(self.net_bits_per_symbol) {
            return Err(NetBitsPerSymbol);
        }
        if !(0. ..=1.).contains(&self.roll_off) {
            return Err(RollOff);
        }
        let (Threshold::EsN0(db) | Threshold::EbN0 { db, .. }) = self.threshold;
        if !(-300. ..=300.).contains(&db) {
            return Err(ThresholdValue);
        }
        let required = match self.threshold {
            Threshold::EsN0(db) => db,
            Threshold::EbN0 {
                db,
                reference_bits_per_symbol: b,
            } => {
                if !positive(b) {
                    return Err(ReferenceBitsPerSymbol);
                }
                db + 10. * b.log10()
            }
        };
        if !(0. ..=300.).contains(&self.implementation_loss_db) {
            return Err(ImplementationLoss);
        }
        if !(0. ..=300.).contains(&self.modulation_loss_db) {
            return Err(ModulationLoss);
        }
        let base = required
            + self.implementation_loss_db
            + self.modulation_loss_db
            + self.required_margin_db;
        if symbol_rates_sps.is_empty() {
            return Err(SymbolRates);
        }
        if !symbol_rates_sps.iter().copied().all(positive) {
            return Err(SymbolRate);
        }
        let mut rates = symbol_rates_sps.to_vec();
        rates.sort_unstable_by(f64::total_cmp);
        if rates.windows(2).any(|p| p[0] == p[1]) {
            return Err(DuplicateSymbolRate);
        }
        let mut clocks = Vec::new();
        for rs in rates
            .into_iter()
            .take_while(|&r| r <= self.allocated_bandwidth_hz)
        {
            let occupied = rs * (1. + self.roll_off);
            if !occupied.is_finite() {
                return Err(NonfiniteArithmetic);
            }
            if occupied > self.allocated_bandwidth_hz {
                continue;
            }
            let info = rs * self.net_bits_per_symbol;
            if !info.is_finite() {
                return Err(NonfiniteArithmetic);
            }
            if info == 0. {
                return Err(InformationRate);
            }
            clocks.push(Clock {
                closure_c_n0_db_hz: base + 10. * rs.log10(),
                symbol_rate_sps: rs,
                information_rate_bps: info,
                occupied_bandwidth_hz: occupied,
            });
        }
        if clocks.is_empty() {
            return Err(NoRateFitsAllocation);
        }
        Ok(clocks)
    }
}
