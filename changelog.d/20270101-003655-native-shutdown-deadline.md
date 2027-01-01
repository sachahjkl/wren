type: Fixed

**Apply the shutdown deadline to native window cleanup.** A stuck window destructor or final worker cannot hold Wren open past the shutdown deadline.
