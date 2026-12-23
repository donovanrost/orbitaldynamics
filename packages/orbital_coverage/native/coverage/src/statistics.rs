use super::geometry::Site;
pub type Span = (f64, f64);
pub type Row = (usize, Vec<f64>, Vec<Span>);
pub type Series = (Vec<f64>, Vec<f64>);

#[derive(Default)]
pub struct Stats {
    pending: Vec<Span>,
    open: Option<Span>,
    saved: Vec<Span>,
    n: usize,
    covered: f64,
    longest: f64,
    first: f64,
    last: f64,
    interior: f64,
    worst: f64,
    squares: f64,
}
pub struct Output {
    pub times: Vec<f64>,
    pub series: Vec<Series>,
    pub save: bool,
}
impl Stats {
    pub fn push(&mut self, span: Span) {
        self.pending.push(span)
    }
    pub fn flush(&mut self, site: &Site, out: &mut Output) {
        self.pending.sort_unstable_by(|a, b| a.0.total_cmp(&b.0));
        for i in 0..self.pending.len() {
            let (a, b) = self.pending[i];
            if let Some((_, end)) = &mut self.open {
                if a <= *end {
                    *end = end.max(b);
                    continue;
                }
                self.close(site, out);
            }
            self.open = Some((a, b));
        }
        self.pending.clear();
    }
    fn close(&mut self, site: &Site, out: &mut Output) {
        let Some((a, b)) = self.open.take() else {
            return;
        };
        let gap = a - self.last;
        let i = out.times.partition_point(|&t| t < a);
        let j = out.times.partition_point(|&t| t <= b);
        let (now, ever) = &mut out.series[site.band];
        if i < j {
            now[i] += site.weight;
            if j < now.len() {
                now[j] -= site.weight
            }
        }
        if self.n == 0 {
            self.first = a;
            ever[i] += site.weight;
        } else {
            self.interior += gap;
            self.worst = self.worst.max(gap);
        }
        self.squares += gap * gap;
        self.n += 1;
        self.covered += b - a;
        self.longest = self.longest.max(b - a);
        self.last = b;
        if out.save {
            self.saved.push((a, b))
        }
    }
    pub fn finish(mut self, site: &Site, out: &mut Output) -> Row {
        self.close(site, out);
        let t = *out.times.last().unwrap();
        let tail = t - self.last;
        if self.n == 0 {
            self.first = t
        }
        let max = self.worst.max(self.first).max(tail);
        let avg = (self.squares + tail * tail) / t;
        (
            self.n,
            vec![
                self.covered / t,
                self.covered / self.n.max(1) as f64,
                self.longest,
                self.interior / self.n.saturating_sub(1).max(1) as f64,
                self.worst,
                max,
                avg,
                avg / 2.,
                max,
                self.first,
                tail,
            ],
            self.saved,
        )
    }
}
