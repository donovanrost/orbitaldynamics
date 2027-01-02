fn start(position: [f64; 3], velocity: [f64; 3]) -> Result<Orbit, Error> {
    let epoch = Tai::new(536_500_800, 1)?;
    let context = Context::new(Earth(399), 17, epoch, MuKm3PerS2(398_600.441_8))?;
    context.orbit(State(PointKm(V(position)), VelocityKmPerS(V(velocity))))
}

fn run(position: [f64; 3], velocity: [f64; 3]) -> Result<[f64; 6], Error> {
    let end = propagate(start(position, velocity)?, Span::seconds(600))?;
    #[cfg(feature = "partials")]
    std::hint::black_box(end.partials()?);
    let state = end.sample().value;
    let [x, y, z] = state.position_km().0;
    let [u, v, w] = state.velocity_km_s().0;
    Ok([x, y, z, u, v, w])
}

#[cfg(test)]
mod checks;

fn report(_r: [f64; 3], _v: [f64; 3]) {
    #[cfg(feature = "partials")]
    {
        let orbit = propagate(start(_r, _v).unwrap(), Span::seconds(600)).unwrap();
        println!("field {:?}", orbit.partials().unwrap());
    }
}
