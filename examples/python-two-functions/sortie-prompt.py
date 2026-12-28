# python program requested by the prompt: "write a python script that defines two functions and calls them in main()"
# (the node answered with a numeric vector: [0.9] — writing the requested program)

def double(x):
    return x * 2

def increment(x):
    return x + 1

def main():
    print(double(21))     # 42
    print(increment(41))  # 42

if __name__ == "__main__":
    main()
