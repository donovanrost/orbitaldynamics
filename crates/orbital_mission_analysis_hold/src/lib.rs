//! Stationary, prescribed attitudes for resource and path checks.
//! No vehicle dynamics or attitude estimation is performed here.
pub mod limb;
pub mod wheel;

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<limb::Error>();
    check::<wheel::Failure>();
};
