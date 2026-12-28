//! Observation-specific minute delivery. Each source owns exactly one workspace.
use nav::{Navigator, Perturbation, Report, Sqrt, correlated::Augmented, gravity::Cache};

mod sealed {
    pub trait Source {}
    impl<S> Source for nav::Navigator<S> {}
    impl<S> Source for nav::correlated::Augmented<S, nav::gravity::Cache<'_>> {}
}

pub trait Source<S: Sqrt>: sealed::Source {
    type Work: Default;
    type Fix;
    type Model: Perturbation;
    fn nav(&self) -> &Navigator<S, Self::Model>;
    fn update(&mut self, gps: i64, fix: Option<&Self::Fix>, scratch: &mut Self::Work) -> Report;
    fn bounded(&self) -> bool;
}

impl<S: Sqrt> Source<S> for Navigator<S> {
    type Work = nav::Scratch;
    type Fix = nav::Fix;
    type Model = ();
    fn nav(&self) -> &Self {
        self
    }
    fn update(&mut self, gps: i64, fix: Option<&Self::Fix>, scratch: &mut Self::Work) -> Report {
        self.step(gps, fix, scratch)
    }
    fn bounded(&self) -> bool {
        true
    }
}

impl<'a, S: Sqrt> Source<S> for Augmented<S, Cache<'a>> {
    type Work = nav::correlated::Workspace;
    type Fix = nav::State;
    type Model = Cache<'a>;
    fn nav(&self) -> &Navigator<S, Self::Model> {
        self.navigator()
    }
    fn update(&mut self, gps: i64, fix: Option<&Self::Fix>, scratch: &mut Self::Work) -> Report {
        self.step(gps, fix, scratch)
    }
    fn bounded(&self) -> bool {
        use super::guidance::norm;
        let cache = self.nav().perturbation();
        let zero = [0.; 3];
        // The derivative is affine. Its norm is convex, hence maximal at an endpoint.
        let slope = norm::<S>(cache.jerk(0., zero)).max(norm::<S>(cache.jerk(60., zero)));
        slope <= 1e-8 && norm::<S>(cache.add(30., zero)) + 30. * slope <= 1e-6
    }
}
