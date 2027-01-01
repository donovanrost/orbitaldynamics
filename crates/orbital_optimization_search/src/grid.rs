//! Epoch-major Cartesian plans. The inputs stay with the caller.
#[derive(Clone, Copy, Debug)]
pub struct Grid {
    len: usize,
    deltas: usize,
}

/// All three indices start at one, including the flattened ordinal.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Cell {
    pub ordinal: usize,
    pub epoch: usize,
    pub delta: usize,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    EmptyAxis,
    SizeOverflow,
    InvalidPage,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::EmptyAxis => f.write_str("empty search axis"),
            Self::SizeOverflow => f.write_str("grid size overflow"),
            Self::InvalidPage => f.write_str("invalid grid page"),
        }
    }
}

impl core::error::Error for Error {}

impl Grid {
    pub fn new(epochs: usize, deltas: usize) -> Result<Self, Error> {
        if epochs == 0 || deltas == 0 {
            return Err(Error::EmptyAxis);
        }
        let len = epochs.checked_mul(deltas).ok_or(Error::SizeOverflow)?;
        Ok(Self { len, deltas })
    }

    pub fn len(self) -> usize {
        self.len
    }
    pub fn is_empty(self) -> bool {
        false
    }

    fn at(self, offset: usize) -> Cell {
        Cell {
            ordinal: offset + 1,
            epoch: offset / self.deltas + 1,
            delta: offset % self.deltas + 1,
        }
    }

    pub fn cell(self, ordinal: usize) -> Option<Cell> {
        (1..=self.len)
            .contains(&ordinal)
            .then(|| self.at(ordinal - 1))
    }

    pub fn iter(self) -> impl ExactSizeIterator<Item = Cell> {
        (0..self.len).map(move |offset| self.at(offset))
    }

    /// Skip a zero-based count of consumed cells. An exhausted cursor
    /// returns an empty page. Advancing past the end is an error.
    pub fn page(
        self,
        consumed: usize,
        limit: usize,
    ) -> Result<impl ExactSizeIterator<Item = Cell>, Error> {
        if consumed > self.len || limit == 0 {
            return Err(Error::InvalidPage);
        }
        let end = consumed + limit.min(self.len - consumed);
        Ok((consumed..end).map(move |offset| self.at(offset)))
    }
}
